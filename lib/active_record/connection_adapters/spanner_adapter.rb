# Copyright 2020 Google LLC
#
# Use of this source code is governed by an MIT-style
# license that can be found in the LICENSE file or at
# https://opensource.org/licenses/MIT.

require "securerandom"
require "google/cloud/spanner"
require "spanner_client_ext"
require "active_record/connection_adapters/abstract_adapter"
require "active_record/connection_adapters/abstract/connection_pool"
require "active_record/connection_adapters/spanner/database_statements"
require "active_record/connection_adapters/spanner/schema_statements"
require "active_record/connection_adapters/spanner/schema_cache"
require "active_record/connection_adapters/spanner/schema_definitions"
require "active_record/connection_adapters/spanner/type_mapping"
require "active_record/connection_adapters/spanner/type_metadata"
require "active_record/connection_adapters/spanner/quoting"
require "active_record/type/spanner/array"
require "active_record/type/spanner/bytes"
require "active_record/type/spanner/spanner_active_record_converter"
require "active_record/type/spanner/time"
require "active_record/type/spanner/uuid"
require "arel/visitors/spanner"
require "activerecord_spanner_adapter/base"
require "activerecord_spanner_adapter/connection"
require "activerecord_spanner_adapter/errors"
require "activerecord_spanner_adapter/information_schema"
require "activerecord_spanner_adapter/primary_key"
require "activerecord_spanner_adapter/transaction"

module ActiveRecord
  if ActiveRecord.version < Gem::Version.new("7.2")
    module ConnectionHandling # :nodoc:
      def spanner_connection config
        connection = ActiveRecordSpannerAdapter::Connection.new config
        connection.connect!
        ConnectionAdapters::SpannerAdapter.new connection, logger, nil, config
      rescue Google::Cloud::NotFoundError => error
        raise ActiveRecord::NoDatabaseError, error.message
      end
    end
  end

  module ConnectionAdapters
    class SpannerAdapter < AbstractAdapter
      ADAPTER_NAME = "spanner".freeze

      include Spanner::Quoting
      include Spanner::DatabaseStatements
      include Spanner::SchemaStatements

      # Determines whether or not to log query binds when executing statements
      class_attribute :log_statement_binds, instance_writer: false, default: false

      attr_accessor :default_sequence_kind
      attr_accessor :use_client_side_id_for_mutations

      def initialize config_or_deprecated_connection, deprecated_logger = nil,
                     deprecated_connection_options = nil, deprecated_config = nil
        if config_or_deprecated_connection.is_a? Hash
          super config_or_deprecated_connection
          @connection = ActiveRecordSpannerAdapter::Connection.new @config
          begin
            @connection.connect!
          rescue Google::Cloud::NotFoundError => error
            raise ActiveRecord::NoDatabaseError, error.message
          end
          @raw_connection ||= @connection
        else
          @connection = config_or_deprecated_connection
          @connection_options = deprecated_connection_options
          super config_or_deprecated_connection, deprecated_logger, deprecated_config
          @raw_connection ||= config_or_deprecated_connection
        end
        # Spanner does not support unprepared statements
        @prepared_statements = true
        # The default for default_sequence_kind will be changed to BIT_REVERSED_POSITIVE
        # in the next major version. The default value is currently DISABLED to prevent
        # breaking changes to existing code.
        @default_sequence_kind = @config.fetch :default_sequence_kind, "DISABLED"
        @use_auto_increment = use_auto_increment?
        @auto_increment_disabled = "DISABLED".casecmp? @default_sequence_kind.to_s
        @use_client_side_id_for_mutations = self.class.type_cast_config_to_boolean(
          @config.fetch(:use_client_side_id_for_mutations, false)
        )
      end

      def use_auto_increment?
        "AUTO_INCREMENT".casecmp? @default_sequence_kind.to_s
      end

      def use_identity?
        return false unless @default_sequence_kind

        !use_auto_increment? && !"DISABLED".casecmp?(@default_sequence_kind.to_s)
      end

      def max_identifier_length
        128
      end

      def native_database_types
        NATIVE_DATABASE_TYPES
      end

      def self.native_database_types
        NATIVE_DATABASE_TYPES
      end

      # Database

      def self.database_exists? config
        connection = ActiveRecordSpannerAdapter::Connection.new config
        connection.connect!
        true
      rescue ActiveRecord::NoDatabaseError, Google::Cloud::NotFoundError
        false
      ensure
        connection&.disconnect!
      end

      # Connection management

      def active?
        @connection.active?
      end

      def disconnect!
        super
        @connection.disconnect!
      end

      def reset!
        super
        @connection.reset!
      end
      alias reconnect! reset!

      def spanner_schema_cache
        @spanner_schema_cache ||= SpannerSchemaCache.new self
      end

      # Spanner Connection API
      delegate :dml_batch?, :ddl_batch?, :abort_batch,
               :isolation_level, :isolation_level=, to: :@connection

      def dml_batch(&)
        ensure_writes_allowed "DML BATCH"
        @connection.dml_batch(&)
      end

      def start_batch_dml
        ensure_writes_allowed "START BATCH DML"
        @connection.start_batch_dml
      end

      def ddl_batch(&)
        ensure_writes_allowed "DDL BATCH"
        @connection.ddl_batch(&)
      end

      def start_batch_ddl
        ensure_writes_allowed "START BATCH DDL"
        @connection.start_batch_ddl
      end

      def run_batch
        ensure_writes_allowed "RUN BATCH"
        @connection.run_batch
      end

      def current_spanner_transaction
        @connection.current_transaction
      end

      # Supported features

      def supports_bulk_alter?
        true
      end

      def supports_common_table_expressions?
        true
      end

      def supports_explain?
        false
      end

      def supports_transaction_isolation?
        true
      end

      def supports_foreign_keys?
        true
      end

      def supports_index_sort_order?
        true
      end

      def supports_insert_on_conflict?
        true
      end
      alias supports_insert_on_duplicate_skip? supports_insert_on_conflict?
      alias supports_insert_on_duplicate_update? supports_insert_on_conflict?
      alias supports_insert_conflict_target? supports_insert_on_conflict?

      def supports_insert_returning?
        true
      end

      def supports_multi_insert?
        true
      end

      def supports_optimizer_hints?
        true
      end

      def supports_primary_key?
        true
      end

      def prefetch_primary_key? _table_name = nil
        true
      end

      def supports_check_constraints?
        true
      end

      def supports_virtual_columns?
        true
      end

      def supports_savepoints?
        false
      end

      # Generate next sequence number for primary key
      def next_sequence_value _sequence_name
        SecureRandom.uuid.gsub("-", "").hex & 0x7FFFFFFFFFFFFFFF
      end

      def return_value_after_insert? column
        column.auto_incremented_by_db? || column.primary_key?
      end

      def arel_visitor
        Arel::Visitors::Spanner.new self
      end

      def build_insert_sql insert
        if current_spanner_transaction&.isolation == :buffered_mutations
          raise "ActiveRecordSpannerAdapter does not support insert_sql with buffered_mutations transaction."
        end

        values_list, = insert.values_list
        prefix = "INSERT"
        if insert.update_duplicates?
          prefix += " OR UPDATE"
        elsif insert.skip_duplicates?
          prefix += " OR IGNORE"
        end
        "#{prefix} #{insert.into} #{values_list}"
      end

      module TypeMapBuilder
        private

        def initialize_type_map m = type_map
          m.register_type "BOOL", Type::Boolean.new
          register_class_with_limit(
            m, %r{^BYTES}i, ActiveRecord::Type::Spanner::Bytes
          )
          m.register_type "DATE", Type::Date.new
          m.register_type "FLOAT64", Type::Float.new
          m.register_type "NUMERIC", Type::Decimal.new
          m.register_type "INT64", Type::Integer.new(limit: 8)
          register_class_with_limit m, %r{^STRING}i, Type::String
          m.register_type "TIMESTAMP", ActiveRecord::Type::Spanner::Time.new
          m.register_type "JSON", ActiveRecord::Type::Json.new
          m.register_type "UUID", ActiveRecord::Type::Spanner::Uuid.new

          register_array_types m
        end

        def register_array_types m
          m.register_type %r{^ARRAY<BOOL>}i, Type::Spanner::Array.new(Type::Boolean.new)
          m.register_type %r{^ARRAY<BYTES\((MAX|d+)\)>}i,
                          Type::Spanner::Array.new(ActiveRecord::Type::Spanner::Bytes.new)
          m.register_type %r{^ARRAY<DATE>}i, Type::Spanner::Array.new(Type::Date.new)
          m.register_type %r{^ARRAY<FLOAT64>}i, Type::Spanner::Array.new(Type::Float.new)
          m.register_type %r{^ARRAY<NUMERIC>}i, Type::Spanner::Array.new(Type::Decimal.new)
          m.register_type %r{^ARRAY<INT64>}i, Type::Spanner::Array.new(Type::Integer.new(limit: 8))
          m.register_type %r{^ARRAY<STRING\((MAX|d+)\)>}i, Type::Spanner::Array.new(Type::String.new)
          m.register_type %r{^ARRAY<TIMESTAMP>}i, Type::Spanner::Array.new(ActiveRecord::Type::Spanner::Time.new)
          m.register_type %r{^ARRAY<JSON>}i, Type::Spanner::Array.new(ActiveRecord::Type::Json.new)
          m.register_type %r{^ARRAY<UUID>}i, Type::Spanner::Array.new(ActiveRecord::Type::Spanner::Uuid.new)
        end

        def extract_limit sql_type
          value = /\((.*)\)/.match sql_type
          return unless value

          value[1] == "MAX" ? "MAX" : value[1].to_i
        end
      end

      class << self
        include TypeMapBuilder
      end

      TYPE_MAP = Type::TypeMap.new.tap { |m| initialize_type_map m }

      private

      def type_map
        TYPE_MAP
      end

      def transform sql
        if ActiveRecord::VERSION::MAJOR >= 8
          preprocess_query sql
        else
          transform_query sql
        end
      end

      # Overwrite the standard log method to be able to translate exceptions.
      # sql, name = "SQL", binds = [], type_casted_binds = [], async: false, &block
      if ActiveRecord::VERSION::MAJOR >= 8
        def log sql, name = "SQL", binds = [], type_casted_binds = [], async: false, &block
          super
        rescue ActiveRecord::StatementInvalid
          raise
        rescue StandardError => e
          raise translate_exception_class(e, sql, binds)
        end
      else
        def log sql, name = "SQL", binds = [], type_casted_binds = [], statement_name = nil, *args
          super
        rescue ActiveRecord::StatementInvalid
          raise
        rescue StandardError => e
          raise translate_exception_class(e, sql, binds)
        end
      end

      def translate_exception exception, message:, sql:, binds:
        if exception.is_a? Google::Cloud::FailedPreconditionError
          case exception.message
          when /.*does not specify a non-null value for these NOT NULL columns.*/,
               /.*must not be NULL.*/
            NotNullViolation.new message, sql: sql, binds: binds
          else
            super
          end
        else
          super
        end
      end
    end
  end
end
