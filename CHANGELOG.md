# Changelog

### 2.7.2 (2026-12-09)

#### Bug Fixes

* enforce read-only mode across all write paths ([#464](https://github.com/googleapis/ruby-spanner-activerecord/issues/464)) 
* isolate cached Spanner clients by credentials ([#473](https://github.com/googleapis/ruby-spanner-activerecord/issues/473)) 
* parameterize schema introspection queries ([#467](https://github.com/googleapis/ruby-spanner-activerecord/issues/467)) 
* preserve transaction options on explicit begin and retry ([#472](https://github.com/googleapis/ruby-spanner-activerecord/issues/472)) 
* use GoogleSQL escaping for identifiers, strings, and binary literals ([#465](https://github.com/googleapis/ruby-spanner-activerecord/issues/465)) 
* validate Spanner optimizer hints and DDL column options ([#466](https://github.com/googleapis/ruby-spanner-activerecord/issues/466)) 

### 2.7.1 (2026-10-19)

#### Documentation

* trigger a release to verify the new publishing pipeline ([#439](https://github.com/googleapis/ruby-spanner-activerecord/issues/439)) 

### 2.7.0 (2026-08-19)

#### Features

* drop ActiveRecord 7.0 support ([#410](https://github.com/googleapis/ruby-spanner-activerecord/issues/410)) 
### Performance Improvements

* avoid method cache invalidation during Arel compilation ([#415](https://github.com/googleapis/ruby-spanner-activerecord/issues/415)) 
* fast O(1) type lookup map in SpannerActiveRecordConverter ([#418](https://github.com/googleapis/ruby-spanner-activerecord/issues/418)) 
* freeze request tag prefixes and prevent duplicate option appends ([#417](https://github.com/googleapis/ruby-spanner-activerecord/issues/417)) 
* memoize Snapshot.from_grpc method arity ([#419](https://github.com/googleapis/ruby-spanner-activerecord/issues/419)) 
* serialize query types and params in a single pass ([#416](https://github.com/googleapis/ruby-spanner-activerecord/issues/416)) 

### 2.6.0 (2026-07-09)

#### Features

* Ruby 3.2 minimum and Ruby 4.0 support ([#397](https://github.com/googleapis/ruby-spanner-activerecord/issues/397)) 

### 2.5.1 (2026-06-30)

#### Bug Fixes

* use DateTime instead of Time for time data type ([#395](https://github.com/googleapis/ruby-spanner-activerecord/issues/395)) 

### 2.5.0 (2026-02-11)

#### Features

* add support for the UUID data type ([#387](https://github.com/googleapis/ruby-spanner-activerecord/issues/387)) 
* support ActiveRecord 8.1.x ([#385](https://github.com/googleapis/ruby-spanner-activerecord/issues/385)) 
#### Documentation

* update README to reflect support for Rails 8.1.x ([#388](https://github.com/googleapis/ruby-spanner-activerecord/issues/388)) 

### 2.4.0 (2026-02-04)

#### Features

* Add automatic PDML fallback for mutation limit errors ([#369](https://github.com/googleapis/ruby-spanner-activerecord/issues/369)) 
* Adding support for exclude_txn_from_change_streams option ([#368](https://github.com/googleapis/ruby-spanner-activerecord/issues/368)) ([1b04c70](https://github.com/googleapis/ruby-spanner-activerecord/commit/1b04c70b4ecec62403449af11827d0f3587acfd0)), closes [#367](https://github.com/googleapis/ruby-spanner-activerecord/issues/367)
* Batch DML support ([#370](https://github.com/googleapis/ruby-spanner-activerecord/issues/370)) 
* support commit_options ([#364](https://github.com/googleapis/ruby-spanner-activerecord/issues/364)) ([0a1020a](https://github.com/googleapis/ruby-spanner-activerecord/commit/0a1020ac60ff9ddaae1634a2178a71bc0de9480c)), closes [#365](https://github.com/googleapis/ruby-spanner-activerecord/issues/365)

### 2.3.0 (2025-05-30)

#### Features

* Add optimizer hint syntax to set a priority in request options ([#363](https://github.com/googleapis/ruby-spanner-activerecord/issues/363)) 
* support ruby 3.4 ([#359](https://github.com/googleapis/ruby-spanner-activerecord/issues/359)) 

### 2.2.0 (2025-04-03)

#### Features

* transaction isolation level ([#355](https://github.com/googleapis/ruby-spanner-activerecord/issues/355)) 

### 2.1.0 (2025-03-17)

#### Features

* support IDENTITY columns for auto-generated primary keys ([#352](https://github.com/googleapis/ruby-spanner-activerecord/issues/352)) 
#### Documentation

* add a test to verify that FOR UPDATE can be used ([#348](https://github.com/googleapis/ruby-spanner-activerecord/issues/348)) 
* update README with the correct supported versions ([#349](https://github.com/googleapis/ruby-spanner-activerecord/issues/349)) 

### 2.0.0 (2025-01-23)

### ⚠ BREAKING CHANGES

* drop support for Rails 6.1 ([#346](https://github.com/googleapis/ruby-spanner-activerecord/issues/346))
* deserialize BYTES to StringIO ([#343](https://github.com/googleapis/ruby-spanner-activerecord/issues/343))

#### Features

* drop support for Rails 6.1 ([#346](https://github.com/googleapis/ruby-spanner-activerecord/issues/346)) 
* support Rails 8.0 ([#331](https://github.com/googleapis/ruby-spanner-activerecord/issues/331)) 
#### Bug Fixes

* deserialize BYTES to StringIO ([#343](https://github.com/googleapis/ruby-spanner-activerecord/issues/343)) 
#### Documentation

* add rails dbconsole to list of limitations ([#224](https://github.com/googleapis/ruby-spanner-activerecord/issues/224)) 

### 1.8.0 (2024-12-12)

#### Features

* INSERT OR [IGNORE|UPDATE] ([#332](https://github.com/googleapis/ruby-spanner-activerecord/issues/332)) 
#### Bug Fixes

* Fixed incorrect argument handling. ([#333](https://github.com/googleapis/ruby-spanner-activerecord/issues/333)) 

### 1.7.0 (2024-12-11)

#### Features

* support Rails 7.2.0 ([#328](https://github.com/googleapis/ruby-spanner-activerecord/issues/328)) 
#### Bug Fixes

* `SpannerAdapter` requires prepared statements to be enabled ([#323](https://github.com/googleapis/ruby-spanner-activerecord/issues/323)) 
* local emulator test ([#320](https://github.com/googleapis/ruby-spanner-activerecord/issues/320)) 

### 1.6.3 (2024-08-31)

#### Bug Fixes

* a few Ruby DSL schema dump bug fixes ([#308](https://github.com/googleapis/ruby-spanner-activerecord/issues/308)) 
#### Documentation

* update bit-reversed sequence sample ([#303](https://github.com/googleapis/ruby-spanner-activerecord/issues/303)) 

### 1.6.2 (2024-02-19)

#### Bug Fixes

* failed to convert active model type to spanner type under certain condition ([#299](https://github.com/googleapis/ruby-spanner-activerecord/issues/299)) 

### 1.6.1 (2024-02-05)

#### Bug Fixes

* _insert_record failed for other adapters ([#298](https://github.com/googleapis/ruby-spanner-activerecord/issues/298)) 

### 1.6.0 (2023-12-20)

#### Features

* interleaved tables with built-in composite pk ([#282](https://github.com/googleapis/ruby-spanner-activerecord/issues/282)) 
* support Query Logs ([#291](https://github.com/googleapis/ruby-spanner-activerecord/issues/291)) 
* support Rails 7.1 ([#278](https://github.com/googleapis/ruby-spanner-activerecord/issues/278)) 

### 1.5.1 (2023-12-12)

#### Bug Fixes

* more permissive arg passthrough for insert_all and upsert_all ([#283](https://github.com/googleapis/ruby-spanner-activerecord/issues/283)) 

### 1.5.0 (2023-11-03)

#### Features

* Drop support for Ruby 2.6 ([#270](https://github.com/googleapis/ruby-spanner-activerecord/issues/270)) 
* translate annotate to tags ([#267](https://github.com/googleapis/ruby-spanner-activerecord/issues/267)) 
#### Documentation

* update README to reference PGAdapter for PG ([#263](https://github.com/googleapis/ruby-spanner-activerecord/issues/263)) 
* update README to reference PGAdapter for PG ([#263](https://github.com/googleapis/ruby-spanner-activerecord/issues/263)) ([#268](https://github.com/googleapis/ruby-spanner-activerecord/issues/268)) 

### 1.4.4 (2023-09-06)

#### Bug Fixes

* Support for changes in Rails 7.0.7. ([#260](https://github.com/googleapis/ruby-spanner-activerecord/issues/260)) 

### 1.4.3 (2023-06-09)

#### Bug Fixes

* unquote string default value ([#253](https://github.com/googleapis/ruby-spanner-activerecord/issues/253)) 

### 1.4.2 (2023-06-01)

#### Bug Fixes

* allow functions to be default values ([#252](https://github.com/googleapis/ruby-spanner-activerecord/issues/252)) 
* use original types for composite primary keys ([#246](https://github.com/googleapis/ruby-spanner-activerecord/issues/246)) 

### 1.4.1 (2023-03-01)

#### Bug Fixes

* wrap default values in () as required ([#238](https://github.com/googleapis/ruby-spanner-activerecord/issues/238)) 
#### Documentation

* call out best practices and dialect compatibility ([#240](https://github.com/googleapis/ruby-spanner-activerecord/issues/240)) 

### 1.4.0 (2023-01-18)

#### Features

* dropped support for Ruby 2.5 ([#236](https://github.com/googleapis/ruby-spanner-activerecord/issues/236)) 

### 1.3.1 (2022-12-15)

#### Bug Fixes

* build error for ruby 2.5 ([#216](https://github.com/googleapis/ruby-spanner-activerecord/issues/216)) 

### 1.3.0 (2022-12-08)

#### Features

* add check constraint support to migrations ([#205](https://github.com/googleapis/ruby-spanner-activerecord/issues/205)) 
* allows passing of type parameter when creating parent_key column ([#195](https://github.com/googleapis/ruby-spanner-activerecord/issues/195)) 
* include index options in the output of SchemaDumper ([#203](https://github.com/googleapis/ruby-spanner-activerecord/issues/203)) 
* schema_dumper should use DDL batch ([#207](https://github.com/googleapis/ruby-spanner-activerecord/issues/207)) 
* support column DEFAULT expressions in migrations ([#196](https://github.com/googleapis/ruby-spanner-activerecord/issues/196)) 
#### Bug Fixes

* ignore no database when recreating ([#208](https://github.com/googleapis/ruby-spanner-activerecord/issues/208)) 
#### Documentation

* fix typo in example of interleaved-tables ([#209](https://github.com/googleapis/ruby-spanner-activerecord/issues/209)) 

### 1.2.2 (2022-08-29)

#### Documentation

* add ActiveRecord 7 as a supported version to the README ([#189](https://github.com/googleapis/ruby-spanner-activerecord/issues/189)) 
* update limitation on interleaved tables and default column values ([#190](https://github.com/googleapis/ruby-spanner-activerecord/issues/190)) 

### 1.2.1 (2022-08-28)

#### Bug Fixes

* Corrected the namespace for the transaction selector class ([#187](https://github.com/googleapis/ruby-spanner-activerecord/issues/187)) 

### 1.2.0 (2022-08-03)

#### Features

* support composite primary keys for interleaved tables ([#175](https://github.com/googleapis/ruby-spanner-activerecord/issues/175)) 

### 1.1.0 (2022-06-24)

#### Features

* Support insert_all and upsert_all with DML and mutations

### 1.0.1 (2022-04-21)

#### Bug Fixes

* ActiveRecord::Type::Spanner::Array does not use element type

#### Documentation

* add limitation of interleaved tables
* fix a couple of minor formatting issues

### 1.0.0 (2021-12-07)

* GA release

### 0.7.1 (2021-11-21)

#### Performance Improvements

* inline BeginTransaction with first statement in the transaction

### 0.7.0 (2021-10-03)

#### Features

* add support for query hints

### 0.6.0 (2021-09-09)

#### Features

* support JSON data type
* support single stale reads
* support stale reads in read-only transactions

### 0.5.0 (2021-08-31)

#### Features

* Add support for NUMERIC type
* Add support for ARRAY data type
* google-cloud-spanner version upgraded to 2.2
* retry session not found
* support and test multiple ActiveRecord versions
* support DDL batches on connection
* support generated columns
* support interleaved indexes + test other index features
* support optimistic locking
* support PDML transactions
* support prepared statements and query cache
* support read only transactions
* support setting attributes to commit timestamp

#### Performance Improvements

* add benchmarks
