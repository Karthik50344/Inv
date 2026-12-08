import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:inventrix/core/errors/failure.dart';
import 'package:inventrix/features/products/domain/usecases/assign_product_barcode.dart';

/// Gives a product a barcode from its detail page. The state is `true`
/// while saving.
class ProductBarcodeCubit extends Cubit<bool> {
  /// Creates the cubit.
  ProductBarcodeCubit(this._assign) : super(false);

  final AssignProductBarcode _assign;

  /// Saves [code] on product [productId]. Returns an error message, or
  /// `null` when it worked.
  Future<String?> assign(String productId, String code) async {
    if (state) {
      return 'Saving…';
    }
    emit(true);
    final result = await _assign(productId, code);
    if (!isClosed) {
      emit(false);
    }
    final failure = result.failureOrNull;
    if (failure == null) {
      return null;
    }
    return failure is ValidationFailure && failure.fieldErrors.isNotEmpty
        ? failure.fieldErrors.values.first
        : failure.userMessage;
  }
}
