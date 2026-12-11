# Copyright 2021 Google LLC
#
# Use of this source code is governed by an MIT-style
# license that can be found in the LICENSE file or at
# https://opensource.org/licenses/MIT.

require "active_record/gem_version"
require "activerecord_spanner_adapter/relation"

module ActiveRecord
  class Base
    VERSION_7_2 = Gem::Version.create "7.2.0"

    # Creates an object (or multiple objects) and saves it to the database. This method will use mutations instead
    # of DML if there is no active transaction, or if the active transaction has been created with the option
    # isolation: :buffered_mutations.
    def self.create!(attributes = nil, &)
      return super unless spanner_adapter?
      return super if active_transaction?

      transaction isolation: :buffered_mutations do
        return super
      end
    end

    def self.create(attributes = nil, &)
      return super unless spanner_adapter?
      return super if active_transaction?

      # Only use mutations to create new records if the primary key is generated client-side.
      isolation = has_auto_generated_primary_key? ? nil : :buffered_mutations
      transaction isolation: isolation do
        return super
      end
    end

    def self.spanner_adapter?
      connection.adapter_name == "spanner"
    end

    def self.buffered_mutations?
      spanner_adapter? && connection&.current_spanner_transaction&.isolation == :buffered_mutations
    end

    def self.dml_batch(&)
      connection.dml_batch(&)
    end

    def self._should_use_standard_insert_record? values
      !(buffered_mutations? || (primary_key && values.is_a?(Hash))) || !spanner_adapter?
    end

    def self.has_auto_generated_primary_key?
      return true if sequence_name
      pk = primary_key
      if pk.is_a? Array
        return pk.any? do |col|
          columns_hash[col].auto_incremented_by_db?
        end
      end
      columns_hash[pk].auto_incremented_by_db?
    end

    def self.is_auto_generated? col
      columns_hash[col]&.auto_incremented_by_db?
    end

    def self._internal_insert_record values
      if ActiveRecord.gem_version < VERSION_7_2
        _insert_record values
      else
        _insert_record nil, values
      end
    end

    def self._insert_record *args
      if ActiveRecord.gem_version < VERSION_7_2
        values, returning = args
      else
        _connection, values, returning = args
      end

      if _should_use_standard_insert_record? values
        return super
      end

      if buffered_mutations?
        connection.ensure_writes_allowed "MUTATION (insert)"
        # Mutations cannot be used in combination with an auto-generated primary key,
        # as mutations do not support a THEN RETURN clause.
        if has_auto_generated_primary_key? \
          && !_has_all_primary_key_values?(primary_key, values) \
          && !connection.use_client_side_id_for_mutations
          raise StatementInvalid, "Mutations cannot be used to create records that use an auto-generated primary key."
        end

        return _buffer_record values, :insert, returning
      end

      _insert_record_dml values, returning
    end

    def self._insert_record_dml values, returning
      primary_key_value = _set_primary_key_value values, false
      im = Arel::InsertManager.new arel_table
      im.insert(values.transform_keys { |name| arel_table[name] })
      result = connection.insert(im, "#{self} Create", primary_key || false, primary_key_value)

      _convert_primary_key result, returning
    end

    def self._set_primary_key_value values, is_mutation
      if primary_key.is_a? Array
        _set_composite_primary_key_values primary_key, values, is_mutation
      else
        _set_single_primary_key_value primary_key, values, is_mutation
      end
    end

    def self._convert_primary_key primary_key_value, returning
      # Rails 7.1 and higher supports composite primary keys, and therefore require the provider to return an array
      # instead of a single value in all cases. The order of the values should be equal to the order of the returning
      # columns (or the primary key if no returning columns were specified).
      return primary_key_value if primary_key_value.is_a?(Array) && primary_key_value.length == 1
      return [primary_key_value] unless primary_key_value.is_a? Array

      # Re-order the returned values according to the returning columns if it is not equal to the primary key of the
      # table.
      keys = returning || primary_key
      return primary_key_value if keys == primary_key

      primary_key_values_hash = primary_key.zip(primary_key_value).to_h
      keys.map do |column|
        primary_key_values_hash[column]
      end
    end

    def self._upsert_record values, returning
      _buffer_record values, :insert_or_update, returning
    end

    def self.insert_all attributes, returning: nil, **_kwargs
      if active_transaction? && buffered_mutations?
        raise NotImplementedError,
              "Spanner does not support skip_duplicates for mutations. " \
              "Use a transaction that uses DML, or use insert! or upsert instead."
      end
      super
    end

    def self.insert! attributes, returning: nil, **kwargs
      return super unless spanner_adapter?
      return super if active_transaction? && !buffered_mutations?

      insert_all! [attributes], returning: returning, **kwargs
    end

    def self.insert_all! attributes, returning: nil, **_kwargs
      return super unless spanner_adapter?
      return super if active_transaction? && !buffered_mutations?

      # This might seem inefficient, but is actually not, as it is only buffering a mutation locally.
      # The mutations will be sent as one batch when the transaction is committed.
      if active_transaction?
        attributes.each do |record|
          _internal_insert_record record
        end
      else
        transaction isolation: :buffered_mutations do
          attributes.each do |record|
            _internal_insert_record record
          end
        end
      end
    end

    def self.upsert attributes, returning: nil, **kwargs
      return super unless spanner_adapter?
      return super if active_transaction? && !buffered_mutations?

      upsert_all [attributes], returning: returning, **kwargs
    end

    def self.upsert_all attributes, returning: nil, unique_by: nil, **kwargs
      return super unless spanner_adapter?
      return super if active_transaction? && !buffered_mutations?

      # This might seem inefficient, but is actually not, as it is only buffering a mutation locally.
      # The mutations will be sent as one batch when the transaction is committed.
      if active_transaction?
        attributes.each do |record|
          _upsert_record record, returning
        end
      else
        transaction isolation: :buffered_mutations do
          attributes.each do |record|
            _upsert_record record, returning
          end
        end
      end
    end

    def self._buffer_record values, method, returning
      connection.ensure_writes_allowed "MUTATION (#{method})"

      primary_key_value =
        if primary_key.is_a? Array
          _set_composite_primary_key_values primary_key, values, true
        else
          _set_single_primary_key_value primary_key, values, true
        end

      metadata = TableMetadata.new self, arel_table
      columns, grpc_values = _create_grpc_values_for_insert metadata, values

      write = Google::Cloud::Spanner::V1::Mutation::Write.new(
        table: arel_table.name,
        columns: columns,
        values: [grpc_values.list_value]
      )
      mutation = Google::Cloud::Spanner::V1::Mutation.new(
        "#{method}": write
      )
      connection.exec_mutation mutation

      _convert_primary_key primary_key_value, returning
    end

    def self._has_all_primary_key_values? primary_key, values
      if primary_key.is_a? Array
        all = TrueClass
        primary_key.each do |key|
          all &&= values.key? key
        end
        all
      else
        values.key? primary_key
      end
    end

    def self._set_composite_primary_key_values primary_key, values, is_mutation
      primary_key.map do |col|
        _set_composite_primary_key_value col, values, is_mutation
      end
    end

    def self._set_composite_primary_key_value primary_key, values, is_mutation
      # The values hash may use either string or symbol keys depending on the
      # caller (upsert_all/insert_all! pass symbol keys). Resolve the existing
      # value the same way the single-column path does, otherwise a missing
      # lookup would silently treat the key as not provided.
      key = values.key?(primary_key) ? primary_key : primary_key.to_sym
      value = values[key]
      # Derive the type from the column definition instead of unconditionally
      # using BigInteger. Casting a non-integer key column (e.g. a STRING key)
      # with BigInteger corrupts the value ("abc" -> 0), which writes a row
      # with the wrong primary key.
      type = type_for_attribute primary_key.to_s

      if value.is_a? ActiveModel::Attribute
        type = value.type
        value = value.value
      end

      return value if is_auto_generated?(primary_key) \
        && !(is_mutation && connection.use_client_side_id_for_mutations)
      return value unless prefetch_primary_key?

      if value.nil?
        value = next_sequence_value
      end

      values[key] = ActiveModel::Attribute.from_database primary_key, value, type

      value
    end

    def self._set_single_primary_key_value primary_key, values, is_mutation
      primary_key_value = values[primary_key] || values[primary_key.to_sym]

      return primary_key_value if has_auto_generated_primary_key? \
        && !(is_mutation && connection.use_client_side_id_for_mutations)
      return primary_key_value unless prefetch_primary_key?

      if primary_key_value.nil?
        primary_key_value = next_sequence_value
        values[primary_key] = ActiveModel::Attribute.from_database primary_key, primary_key_value,
                                                                   ActiveModel::Type::BigInteger.new
      end

      primary_key_value
    end

    # Deletes all records of this class. This method will use mutations instead of DML if there is no active
    # transaction, or if the active transaction has been created with the option isolation: :buffered_mutations.
    def self.delete_all
      return super unless spanner_adapter?
      return super if active_transaction?

      transaction isolation: :buffered_mutations do
        return super
      end
    end

    def self.active_transaction?
      current_transaction = connection.current_transaction
      !(current_transaction.nil? || current_transaction.is_a?(ConnectionAdapters::NullTransaction))
    end

    def self.unwrap_attribute attr_or_value
      if attr_or_value.is_a? ActiveModel::Attribute
        attr_or_value.value
      else
        attr_or_value
      end
    end

    # Updates the given attributes of the object in the database. This method will use mutations instead
    # of DML if there is no active transaction, or if the active transaction has been created with the option
    # isolation: :buffered_mutations.
    def update attributes
      return super unless self.class.spanner_adapter?
      return super if self.class.active_transaction?

      transaction isolation: :buffered_mutations do
        return super
      end
    end

    # Deletes the object in the database. This method will use mutations instead
    # of DML if there is no active transaction, or if the active transaction has been created with the option
    # isolation: :buffered_mutations.
    def destroy
      return super unless self.class.spanner_adapter?
      return super if self.class.active_transaction?

      transaction isolation: :buffered_mutations do
        return super
      end
    end

    private

    def self._create_grpc_values_for_insert metadata, values
      serialized_values = []
      columns = []
      values.each_pair do |k, v|
        serialized_values << ActiveRecord::Type::Spanner::SpannerActiveRecordConverter
                             .serialize_with_transaction_isolation_level(metadata.type(k),
                                                                         unwrap_attribute(v),
                                                                         :mutation)
        columns << metadata.arel_table[k].name
      end
      [columns, Google::Protobuf::Value.new(list_value:
        Google::Protobuf::ListValue.new(
          values: serialized_values.map do |value|
            Google::Cloud::Spanner::Convert.object_to_grpc_value value
          end
        ))]
    end
    private_class_method :_create_grpc_values_for_insert

    def _update_row attribute_names, attempted_action = "update"
      return super unless self.class.buffered_mutations?

      self.class.connection.ensure_writes_allowed "MUTATION (update)"
      if locking_enabled?
        _execute_version_check attempted_action
        attribute_names << self.class.locking_column
        self[self.class.locking_column] += 1
      end

      metadata = TableMetadata.new self.class, self.class.arel_table
      values = attributes_with_values attribute_names
      columns, grpc_values = _create_grpc_values_for_update metadata, values

      mutation = Google::Cloud::Spanner::V1::Mutation.new(
        update: Google::Cloud::Spanner::V1::Mutation::Write.new(
          table: self.class.arel_table.name,
          columns: columns,
          values: [grpc_values.list_value]
        )
      )
      self.class.connection.exec_mutation mutation
      1 # Affected rows
    end

    def _create_grpc_values_for_update metadata, values
      constraints = {}
      keys = self.class.primary_and_parent_key
      keys.each do |key|
        constraints[key] = attribute_in_database key
      end

      # Use both the where values + the values that are actually set.
      all_values = [constraints, values]
      all_serialized_values = []
      all_columns = []
      all_values.each do |h|
        h.each_pair do |k, v|
          all_serialized_values << ActiveRecord::Type::Spanner::SpannerActiveRecordConverter
                                   .serialize_with_transaction_isolation_level(metadata.type(k),
                                                                               self.class.unwrap_attribute(v),
                                                                               :mutation)
          all_columns << metadata.arel_table[k].name
        end
      end
      [all_columns, Google::Protobuf::Value.new(list_value:
        Google::Protobuf::ListValue.new(
          values: all_serialized_values.map do |value|
            Google::Cloud::Spanner::Convert.object_to_grpc_value value
          end
        ))]
    end

    def destroy_row
      return super unless self.class.buffered_mutations?

      _delete_row
    end

    def _delete_row
      return super unless self.class.buffered_mutations?

      self.class.connection.ensure_writes_allowed "MUTATION (delete)"
      if locking_enabled?
        _execute_version_check "destroy"
      end

      metadata = TableMetadata.new self.class, self.class.arel_table
      keys = self.class.primary_and_parent_key
      serialized_values = serialize_keys metadata, keys
      list_value = Google::Protobuf::ListValue.new(
        values: serialized_values.map do |value|
          Google::Cloud::Spanner::Convert.object_to_grpc_value value
        end
      )
      mutation = Google::Cloud::Spanner::V1::Mutation.new(
        delete: Google::Cloud::Spanner::V1::Mutation::Delete.new(
          table: self.class.arel_table.name,
          key_set: { keys: [list_value] }
        )
      )
      self.class.connection.exec_mutation mutation
      1 # Affected rows
    end

    def serialize_keys metadata, keys
      keys.map do |key|
        ActiveRecord::Type::Spanner::SpannerActiveRecordConverter
          .serialize_with_transaction_isolation_level(metadata.type(key),
                                                      attribute_in_database(key),
                                                      :mutation)
      end
    end

    def _execute_version_check attempted_action # rubocop:disable Metrics/AbcSize
      locking_column = self.class.locking_column
      previous_lock_value = read_attribute_before_type_cast locking_column

      connection = self.class.connection
      primary_key = self.class.primary_key
      if primary_key.is_a? Array
        pk_conditions = []
        params = {}
        param_types = {}
        id = id_in_database
        primary_key.each_with_index do |col, idx|
          pk_conditions << "#{connection.quote_column_name col}=@id#{idx}"

          params["id#{idx}"] = id[idx]
          param_types["id#{idx}"] = :INT64
        end
        pk_sql = pk_conditions.join " AND "
        params["lock_version"] = previous_lock_value
        param_types["lock_version"] = :INT64
      else
        pk_sql = "#{connection.quote_column_name primary_key} = @id"
        params = { "id" => id_in_database, "lock_version" => previous_lock_value }
        param_types = { "id" => :INT64, "lock_version" => :INT64 }
      end

      # We need to check the version using a SELECT query, as a mutation cannot include a WHERE clause.
      sql = "SELECT 1 FROM #{connection.quote_table_name self.class.arel_table.name} " \
            "WHERE #{pk_sql} AND #{connection.quote_column_name locking_column} = @lock_version"
      locked_row = connection.raw_connection.execute_query sql, params: params, types: param_types
      raise ActiveRecord::StaleObjectError.new(self, attempted_action) unless locked_row.rows.any?
    end
  end
end
