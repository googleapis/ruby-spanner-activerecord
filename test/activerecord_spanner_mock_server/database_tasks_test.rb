# Copyright 2026 Google LLC
#
# Use of this source code is governed by an MIT-style
# license that can be found in the LICENSE file or at
# https://opensource.org/licenses/MIT.
#
# frozen_string_literal: true

require_relative "./base_spanner_mock_server_test"
require "active_record/tasks/spanner_database_tasks"

module MockServerTests
  class DatabaseTasksTest < BaseSpannerMockServerTest
    def setup
      super
      @original_configurations = ActiveRecord::Base.configurations
      @original_disable_environment_check = ENV["DISABLE_DATABASE_ENVIRONMENT_CHECK"]
      @original_rails_env = ENV["RAILS_ENV"]
      @original_tasks_env = begin
        ActiveRecord::Tasks::DatabaseTasks.env
      rescue NameError
        nil
      end
      ENV.delete "DISABLE_DATABASE_ENVIRONMENT_CHECK"
    end

    def teardown
      ENV["DISABLE_DATABASE_ENVIRONMENT_CHECK"] = @original_disable_environment_check
      ENV["RAILS_ENV"] = @original_rails_env
      ActiveRecord::Base.configurations = @original_configurations
      ActiveRecord::Tasks::DatabaseTasks.env = @original_tasks_env
      super
    end

    def test_initialize_accepts_hash_and_database_configs
      config_hash = mock_database_config
      hash_config = ActiveRecord::DatabaseConfigurations::HashConfig.new("test", "primary", config_hash)
      url = "spanner:///testdb?project=test-project&instance=test-instance&emulator_host=localhost:#{@port}"
      url_config = ActiveRecord::DatabaseConfigurations::UrlConfig.new("test", "primary", url)

      assert ActiveRecord::Tasks::SpannerDatabaseTasks.using_database_configurations?

      tasks_from_hash = ActiveRecord::Tasks::SpannerDatabaseTasks.new config_hash
      tasks_from_hash_config = ActiveRecord::Tasks::DatabaseTasks.send :database_adapter_for, hash_config
      tasks_from_url_config = ActiveRecord::Tasks::DatabaseTasks.send :database_adapter_for, url_config

      [tasks_from_hash, tasks_from_hash_config, tasks_from_url_config].each do |tasks|
        assert_instance_of ActiveRecord::Tasks::SpannerDatabaseTasks, tasks
        connection = tasks.instance_variable_get :@connection
        assert_equal "test-instance", connection.instance_id
        assert_equal "testdb", connection.database_id
        assert_nil tasks.charset
        assert_nil tasks.collation
      end

      if ActiveRecord.gem_version >= Gem::Version.create("8.1.0")
        assert_kind_of ActiveRecord::Tasks::AbstractTasks, tasks_from_hash_config
        assert_respond_to tasks_from_hash_config, :check_current_protected_environment!
      end
    end

    def test_check_protected_environments_passes_for_matching_environment
      configure_environment "test"
      register_metadata_tables_and_environment "test"
      @mock.requests.clear

      ActiveRecord::Tasks::DatabaseTasks.check_protected_environments! "test"

      sql_requests = @mock.requests.select { |request| request.is_a? Google::Cloud::Spanner::V1::ExecuteSqlRequest }
      assert(sql_requests.any? { |request| request.sql.include?("`schema_migrations`") })
      assert(sql_requests.any? { |request| request.sql.include?("`ar_internal_metadata`") })
    end

    def test_check_protected_environments_raises_for_protected_environment
      configure_environment "production"
      register_metadata_tables_and_environment "production"

      error = assert_raises ActiveRecord::ProtectedEnvironmentError do
        ActiveRecord::Tasks::DatabaseTasks.check_protected_environments! "production"
      end
      assert_match(/production/, error.message)
    end

    def test_check_protected_environments_raises_for_environment_mismatch
      configure_environment "test"
      register_metadata_tables_and_environment "development"

      error = assert_raises ActiveRecord::EnvironmentMismatchError do
        ActiveRecord::Tasks::DatabaseTasks.check_protected_environments! "test"
      end
      assert_match(/development/, error.message)
      assert_match(/test/, error.message)
    end

    def test_check_protected_environments_ignores_nonexistent_database
      configure_environment "test", database: "nonexistent-db"
      @mock.requests.clear
      # MigrationContext#current_version rescues the first NoDatabaseError and returns nil,
      # so last_stored_environment connects again when checking internal_metadata.table_exists?.
      2.times do
        @mock.push_error(
          "create_session",
          GRPC::BadStatus.new(
            GRPC::Core::StatusCodes::NOT_FOUND,
            "Database not found: projects/test-project/instances/test-instance/databases/nonexistent-db"
          )
        )
      end

      ActiveRecord::Tasks::DatabaseTasks.check_protected_environments! "test"

      create_requests = @mock.requests.select { |request| request.is_a? Google::Cloud::Spanner::V1::CreateSessionRequest }
      refute_empty create_requests
      assert(create_requests.all? { |request| request.database.end_with?("/databases/nonexistent-db") })
    end

    def test_check_protected_environments_propagates_non_not_found_errors
      configure_environment "test", database: "restricted-db"
      @mock.push_error(
        "create_session",
        GRPC::BadStatus.new(GRPC::Core::StatusCodes::PERMISSION_DENIED, "Permission denied")
      )

      error = assert_raises Google::Cloud::PermissionDeniedError do
        ActiveRecord::Tasks::DatabaseTasks.check_protected_environments! "test"
      end
      assert_match(/Permission denied/, error.message)
    end

    def test_connection_raises_no_database_error_preserving_message_and_cause
      error_message = "Database not found: projects/test-project/instances/test-instance/databases/missing-db"
      @mock.push_error(
        "create_session",
        GRPC::BadStatus.new(GRPC::Core::StatusCodes::NOT_FOUND, error_message)
      )

      ActiveRecord::Base.establish_connection mock_database_config(database: "missing-db")
      error = assert_raises ActiveRecord::NoDatabaseError do
        ActiveRecord::Base.connection
      end
      assert_includes error.message, error_message
      assert_instance_of Google::Cloud::NotFoundError, error.cause
    end

    def test_connection_propagates_non_not_found_errors
      @mock.push_error(
        "create_session",
        GRPC::BadStatus.new(GRPC::Core::StatusCodes::PERMISSION_DENIED, "Permission denied")
      )

      ActiveRecord::Base.establish_connection mock_database_config(database: "restricted-db")
      error = assert_raises Google::Cloud::PermissionDeniedError do
        ActiveRecord::Base.connection
      end
      assert_match(/Permission denied/, error.message)
    end

    def test_database_exists_handles_not_found_releases_session_and_propagates_other_errors
      @mock.requests.clear

      assert ActiveRecord::ConnectionAdapters::SpannerAdapter.database_exists?(mock_database_config)
      delete_requests = @mock.requests.select { |request| request.is_a? Google::Cloud::Spanner::V1::DeleteSessionRequest }
      assert_equal 1, delete_requests.length
      assert delete_requests.first.name.start_with?(
        "projects/test-project/instances/test-instance/databases/testdb/sessions/"
      )

      @mock.requests.clear
      @mock.push_error(
        "create_session",
        GRPC::BadStatus.new(GRPC::Core::StatusCodes::NOT_FOUND, "Database not found")
      )
      refute ActiveRecord::ConnectionAdapters::SpannerAdapter.database_exists?(mock_database_config)
      assert_empty(@mock.requests.select { |request| request.is_a? Google::Cloud::Spanner::V1::DeleteSessionRequest })

      @mock.requests.clear
      @mock.push_error(
        "create_session",
        GRPC::BadStatus.new(GRPC::Core::StatusCodes::PERMISSION_DENIED, "Permission denied")
      )
      error = assert_raises Google::Cloud::PermissionDeniedError do
        ActiveRecord::ConnectionAdapters::SpannerAdapter.database_exists?(mock_database_config)
      end
      assert_match(/Permission denied/, error.message)
      assert_empty(@mock.requests.select { |request| request.is_a? Google::Cloud::Spanner::V1::DeleteSessionRequest })
    end

    private

    def mock_database_config database: "testdb"
      {
        "adapter" => "spanner",
        "emulator_host" => "localhost:#{@port}",
        "project" => "test-project",
        "instance" => "test-instance",
        "database" => database
      }
    end

    def configure_environment environment, database: "testdb"
      ENV["RAILS_ENV"] = environment
      ActiveRecord::Tasks::DatabaseTasks.env = environment
      ActiveRecord::Base.configurations = {
        environment => mock_database_config(database: database)
      }
    end

    def register_metadata_tables_and_environment stored_environment
      register_all_tables_with_metadata
      register_single_table_result "schema_migrations"
      register_single_table_result "ar_internal_metadata"
      register_schema_migrations_version "20261217000001"
      register_ar_internal_metadata_environment stored_environment
    end

    def register_all_tables_with_metadata
      sql = "SELECT TABLE_CATALOG, TABLE_SCHEMA, TABLE_NAME, PARENT_TABLE_NAME, ON_DELETE_ACTION " \
            "FROM INFORMATION_SCHEMA.TABLES WHERE TABLE_SCHEMA=@schema_name"
      result_set = build_tables_result_set ["schema_migrations", "ar_internal_metadata"]
      @mock.put_statement_result sql, StatementResult.new(result_set), params: { schema_name: "" }
    end

    def register_single_table_result table_name
      sql = "SELECT TABLE_CATALOG, TABLE_SCHEMA, TABLE_NAME, PARENT_TABLE_NAME, ON_DELETE_ACTION " \
            "FROM INFORMATION_SCHEMA.TABLES WHERE TABLE_SCHEMA=@schema_name AND TABLE_NAME=@table_name"
      result_set = build_tables_result_set [table_name]
      @mock.put_statement_result sql, StatementResult.new(result_set), params: { schema_name: "", table_name: table_name }
    end

    def build_tables_result_set table_names
      metadata = ResultSetMetadata.new row_type: StructType.new
      metadata.row_type.fields.push(
        Field.new(name: "TABLE_CATALOG", type: Type.new(code: TypeCode::STRING)),
        Field.new(name: "TABLE_SCHEMA", type: Type.new(code: TypeCode::STRING)),
        Field.new(name: "TABLE_NAME", type: Type.new(code: TypeCode::STRING)),
        Field.new(name: "PARENT_TABLE_NAME", type: Type.new(code: TypeCode::STRING)),
        Field.new(name: "ON_DELETE_ACTION", type: Type.new(code: TypeCode::STRING))
      )
      result_set = ResultSet.new metadata: metadata
      table_names.each do |table_name|
        row = ListValue.new
        row.values.push(
          Value.new(string_value: ""),
          Value.new(string_value: ""),
          Value.new(string_value: table_name),
          Value.new(null_value: "NULL_VALUE"),
          Value.new(null_value: "NULL_VALUE")
        )
        result_set.rows.push row
      end
      result_set
    end

    def register_schema_migrations_version version
      sql = "SELECT `schema_migrations`.`version` FROM `schema_migrations` ORDER BY `schema_migrations`.`version` ASC"
      metadata = ResultSetMetadata.new row_type: StructType.new
      metadata.row_type.fields.push Field.new(name: "version", type: Type.new(code: TypeCode::STRING))
      result_set = ResultSet.new metadata: metadata
      row = ListValue.new
      row.values.push Value.new(string_value: version)
      result_set.rows.push row
      @mock.put_statement_result sql, StatementResult.new(result_set)
    end

    def register_ar_internal_metadata_environment stored_environment
      sql = "SELECT * FROM `ar_internal_metadata` WHERE `ar_internal_metadata`.`key` = @p1 " \
            "ORDER BY `ar_internal_metadata`.`key` ASC LIMIT 1"
      metadata = ResultSetMetadata.new row_type: StructType.new
      metadata.row_type.fields.push(
        Field.new(name: "key", type: Type.new(code: TypeCode::STRING)),
        Field.new(name: "value", type: Type.new(code: TypeCode::STRING)),
        Field.new(name: "created_at", type: Type.new(code: TypeCode::TIMESTAMP)),
        Field.new(name: "updated_at", type: Type.new(code: TypeCode::TIMESTAMP))
      )
      result_set = ResultSet.new metadata: metadata
      row = ListValue.new
      row.values.push(
        Value.new(string_value: "environment"),
        Value.new(string_value: stored_environment),
        Value.new(string_value: "2026-12-17T00:00:00Z"),
        Value.new(string_value: "2026-12-17T00:00:00Z")
      )
      result_set.rows.push row
      @mock.put_statement_result sql, StatementResult.new(result_set)
    end
  end
end
