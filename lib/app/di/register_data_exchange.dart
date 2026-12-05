import 'package:get_it/get_it.dart';
import 'package:inventrix/core/database/app_database.dart';
import 'package:inventrix/core/result/result.dart';
import 'package:inventrix/core/services/clock.dart';
import 'package:inventrix/core/services/id_generator.dart';
import 'package:inventrix/core/services/transaction_runner.dart';
import 'package:inventrix/features/categories/domain/repositories/category_repository.dart';
import 'package:inventrix/features/categories/domain/usecases/create_category.dart';
import 'package:inventrix/features/categories/domain/usecases/update_category.dart';
import 'package:inventrix/features/customers/domain/repositories/customer_repository.dart';
import 'package:inventrix/features/customers/domain/usecases/create_customer.dart';
import 'package:inventrix/features/customers/domain/usecases/update_customer.dart';
import 'package:inventrix/features/data_exchange/data/adapters/category_adapter.dart';
import 'package:inventrix/features/data_exchange/data/adapters/party_adapter.dart';
import 'package:inventrix/features/data_exchange/data/adapters/product_adapter.dart';
import 'package:inventrix/features/data_exchange/data/adapters/unit_adapter.dart';
import 'package:inventrix/features/data_exchange/data/repositories/drift_data_exchange_history_repository.dart';
import 'package:inventrix/features/data_exchange/data/services/archive_spreadsheet_codec.dart';
import 'package:inventrix/features/data_exchange/data/services/platform_data_file_gateway.dart';
import 'package:inventrix/features/data_exchange/domain/repositories/data_exchange_history_repository.dart';
import 'package:inventrix/features/data_exchange/domain/services/data_file_gateway.dart';
import 'package:inventrix/features/data_exchange/domain/services/dataset_registry.dart';
import 'package:inventrix/features/data_exchange/domain/services/spreadsheet_codec.dart';
import 'package:inventrix/features/data_exchange/domain/usecases/build_template.dart';
import 'package:inventrix/features/data_exchange/domain/usecases/commit_import.dart';
import 'package:inventrix/features/data_exchange/domain/usecases/export_data.dart';
import 'package:inventrix/features/data_exchange/domain/usecases/history_use_cases.dart';
import 'package:inventrix/features/data_exchange/domain/usecases/load_import_file.dart';
import 'package:inventrix/features/data_exchange/domain/usecases/plan_import.dart';
import 'package:inventrix/features/data_exchange/presentation/bloc/data_center_cubit.dart';
import 'package:inventrix/features/data_exchange/presentation/bloc/data_export_cubit.dart';
import 'package:inventrix/features/data_exchange/presentation/bloc/data_import_cubit.dart';
import 'package:inventrix/features/products/domain/repositories/product_repository.dart';
import 'package:inventrix/features/products/domain/repositories/unit_repository.dart';
import 'package:inventrix/features/products/domain/services/product_validator.dart';
import 'package:inventrix/features/products/domain/usecases/create_product.dart';
import 'package:inventrix/features/products/domain/usecases/create_unit.dart';
import 'package:inventrix/features/products/domain/usecases/update_product.dart';
import 'package:inventrix/features/products/domain/usecases/update_unit.dart';
import 'package:inventrix/features/settings/domain/repositories/settings_repository.dart';
import 'package:inventrix/features/settings/domain/repositories/tax_rate_repository.dart';
import 'package:inventrix/features/suppliers/domain/repositories/supplier_repository.dart';
import 'package:inventrix/features/suppliers/domain/usecases/create_supplier.dart';
import 'package:inventrix/features/suppliers/domain/usecases/update_supplier.dart';
import 'package:inventrix/shared/domain/audit/audit_log_repository.dart';

/// Registers the Import & Export Center. It has its own codecs, adapters and
/// history; the auditor export package is not used.
void registerDataExchange(GetIt g) {
  g
    ..registerLazySingleton<SpreadsheetCodec>(
      () => const ArchiveSpreadsheetCodec(),
    )
    ..registerLazySingleton<DataFileGateway>(
      () => const PlatformDataFileGateway(),
    )
    ..registerLazySingleton<DataExchangeHistoryRepository>(
      () => DriftDataExchangeHistoryRepository(g<AppDatabase>()),
    )
    ..registerLazySingleton<DatasetRegistry>(
      () => DatasetRegistry([
        CategoryAdapter(
          categories: g<CategoryRepository>(),
          create: g<CreateCategory>(),
          update: g<UpdateCategory>(),
        ),
        UnitAdapter(
          units: g<UnitRepository>(),
          create: g<CreateUnit>(),
          update: g<UpdateUnit>(),
        ),
        ProductAdapter(
          products: g<ProductRepository>(),
          categories: g<CategoryRepository>(),
          units: g<UnitRepository>(),
          taxRates: g<TaxRateRepository>(),
          validator: g<ProductValidator>(),
          create: g<CreateProduct>(),
          update: g<UpdateProduct>(),
          settings: g<SettingsRepository>(),
        ),
        _customers(g),
        _suppliers(g),
      ]),
    )
    ..registerLazySingleton(
      () => LoadImportFile(codec: g<SpreadsheetCodec>()),
    )
    ..registerLazySingleton(() => PlanImport(registry: g<DatasetRegistry>()))
    ..registerLazySingleton(
      () => CommitImport(
        registry: g<DatasetRegistry>(),
        transactions: g<TransactionRunner>(),
        history: g<DataExchangeHistoryRepository>(),
        audit: g<AuditLogRepository>(),
        ids: g<IdGenerator>(),
        clock: g<Clock>(),
      ),
    )
    ..registerLazySingleton(
      () => ExportData(
        registry: g<DatasetRegistry>(),
        codec: g<SpreadsheetCodec>(),
        history: g<DataExchangeHistoryRepository>(),
        ids: g<IdGenerator>(),
        clock: g<Clock>(),
      ),
    )
    ..registerLazySingleton(
      () => BuildTemplate(
        registry: g<DatasetRegistry>(),
        codec: g<SpreadsheetCodec>(),
      ),
    )
    ..registerLazySingleton(
      () => ListDataExchangeHistory(g<DataExchangeHistoryRepository>()),
    )
    ..registerLazySingleton(
      () => GetDataExchangeHistoryEntry(g<DataExchangeHistoryRepository>()),
    )
    ..registerFactory(
      () => DataCenterCubit(
        history: g<ListDataExchangeHistory>(),
        template: g<BuildTemplate>(),
        files: g<DataFileGateway>(),
      ),
    )
    ..registerFactory(
      () => DataExportCubit(
        registry: g<DatasetRegistry>(),
        export: g<ExportData>(),
        files: g<DataFileGateway>(),
      ),
    )
    ..registerFactory(
      () => DataImportCubit(
        registry: g<DatasetRegistry>(),
        load: g<LoadImportFile>(),
        plan: g<PlanImport>(),
        commit: g<CommitImport>(),
        files: g<DataFileGateway>(),
      ),
    );
}

PartyAdapter _customers(GetIt g) {
  final customers = g<CustomerRepository>();
  final create = g<CreateCustomer>();
  final update = g<UpdateCustomer>();
  return PartyAdapter(
    spec: partyDatasetSpec(
      id: 'customers',
      label: 'Customers',
      description: 'People and businesses you sell to.',
    ),
    settings: g<SettingsRepository>(),
    load: () async {
      final r = await customers.search(includeArchived: true);
      final list = r.valueOrNull;
      if (list == null) {
        return Result.failure(r.failureOrNull!);
      }
      return Result.success([
        for (final c in list)
          if (!c.isWalkIn)
            PartyView(
              id: c.id,
              name: c.name,
              phone: c.phone,
              email: c.email,
              address: c.address,
              city: c.city,
              state: c.state,
              postalCode: c.postalCode,
              taxId: c.taxId,
              notes: c.notes,
              openingBalance: c.openingBalance,
              updatedAt: c.updatedAt,
              archived: c.isArchived,
            ),
      ]);
    },
    create: (draft) async {
      final r = await create(draft);
      final c = r.valueOrNull;
      return c == null ? Result.failure(r.failureOrNull!) : Result.success(c.id);
    },
    update: (id, draft) async {
      final r = await update(id, draft);
      return r.isFailure
          ? Result.failure(r.failureOrNull!)
          : const Result.success(null);
    },
  );
}

PartyAdapter _suppliers(GetIt g) {
  final suppliers = g<SupplierRepository>();
  final create = g<CreateSupplier>();
  final update = g<UpdateSupplier>();
  return PartyAdapter(
    spec: partyDatasetSpec(
      id: 'suppliers',
      label: 'Suppliers',
      description: 'People and businesses you buy from.',
    ),
    settings: g<SettingsRepository>(),
    load: () async {
      final r = await suppliers.search(includeArchived: true);
      final list = r.valueOrNull;
      if (list == null) {
        return Result.failure(r.failureOrNull!);
      }
      return Result.success([
        for (final s in list)
          PartyView(
            id: s.id,
            name: s.name,
            phone: s.phone,
            email: s.email,
            address: s.address,
            city: s.city,
            state: s.state,
            postalCode: s.postalCode,
            taxId: s.taxId,
            notes: s.notes,
            openingBalance: s.openingBalance,
            updatedAt: s.updatedAt,
            archived: s.isArchived,
          ),
      ]);
    },
    create: (draft) async {
      final r = await create(draft);
      final s = r.valueOrNull;
      return s == null ? Result.failure(r.failureOrNull!) : Result.success(s.id);
    },
    update: (id, draft) async {
      final r = await update(id, draft);
      return r.isFailure
          ? Result.failure(r.failureOrNull!)
          : const Result.success(null);
    },
  );
}
