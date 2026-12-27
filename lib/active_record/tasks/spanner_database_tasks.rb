# Copyright 2020 Google LLC
#
# Use of this source code is governed by an MIT-style
# license that can be found in the LICENSE file or at
# https://opensource.org/licenses/MIT.

require "active_record/connection_adapters/spanner_adapter"

module ActiveRecord
  module Tasks
    # ActiveRecord 8.1+ extracts shared database task behavior (such as
    # `check_current_protected_environment!`) into `AbstractTasks`.
    SpannerDatabaseTasksBase =
      defined?(ActiveRecord::Tasks::AbstractTasks) ? ActiveRecord::Tasks::AbstractTasks : Object
    private_constant :SpannerDatabaseTasksBase

    class SpannerDatabaseTasks < SpannerDatabaseTasksBase
      def self.using_database_configurations?
        true
      end

      def initialize config
        if config.respond_to? :configuration_hash
          super if SpannerDatabaseTasksBase != Object
          configuration = config.configuration_hash
        else
          configuration = config.symbolize_keys
          @configuration_hash = configuration if SpannerDatabaseTasksBase != Object
        end
        @connection = ActiveRecordSpannerAdapter::Connection.new configuration
      end

      def create
        @connection.create_database
      rescue Google::Cloud::Error => error
        if error.instance_of? Google::Cloud::AlreadyExistsError
          raise ActiveRecord::DatabaseAlreadyExists
        end

        raise error
      end

      def drop
        @connection.database.drop
      end

      def purge
        begin
          drop
        rescue ActiveRecord::NoDatabaseError
          # ignored; create the database
        end

        create
      end

      def charset
        nil
      end

      def collation
        nil
      end

      def structure_dump filename, _extra_flags
        file = File.open filename, "w"
        ignore_tables = ActiveRecord::SchemaDumper.ignore_tables

        if ignore_tables.any?
          index_regx = /^CREATE(.*)INDEX(.*)ON (#{ignore_tables.join '|'})\(/
          table_regx = /^CREATE TABLE (#{ignore_tables.join '|'})/
        end

        @connection.database.ddl(force: true).each do |statement|
          next if ignore_tables.any? &&
                  (table_regx =~ statement || index_regx =~ statement)
          file.write statement
          file.write ";\n"
        end
      ensure
        file.close
      end

      def structure_load filename, _extra_flags
        statements = File.read(filename).split(";").map(&:strip).reject(&:empty?)
        ddls = statements.select { |s| s =~ /^(CREATE|ALTER|DROP|GRANT|REVOKE|ANALYZE)/ }
        @connection.execute_ddl ddls

        client = @connection.spanner.client @connection.instance_id,
                                            @connection.database_id
        dmls = statements.reject { |s| s =~ /^(CREATE|ALTER|DROP|GRANT|REVOKE|ANALYZE)/ }

        client.transaction do |tx|
          dmls.each { |dml| tx.execute_query dml }
        end
      end
    end

    DatabaseTasks.register_task(
      /spanner/,
      "ActiveRecord::Tasks::SpannerDatabaseTasks"
    )
  end
end
