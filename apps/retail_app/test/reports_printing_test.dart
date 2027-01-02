import 'package:flutter_test/flutter_test.dart';
import 'package:roventis_retail/core/database/app_database.dart';
import 'package:roventis_retail/features/checkout/receipt.dart';
import 'package:roventis_retail/features/printing/receipt_pdf.dart';
import 'package:roventis_retail/features/reports/report_service.dart';

import 'test_setup.dart';

void main() {
  ensureSqlite3ForTests();
  TestWidgetsFlutterBinding.ensureInitialized();
  test('report service aggregates empty db and csv', () async {
    final db = AppDatabase.memory();
    addTearDown(db.close);
    await db.seedIfEmpty();
    final now = DateTime.now();
    final r = await ReportService(db).load(
      DateTime(now.year, now.month, now.day - 6),
      DateTime(now.year, now.month, now.day + 1),
    );
    expect(r.saleCount, 0);
    expect(r.inventory, isNotEmpty);
    expect(reportCsv(r), contains('summary,sales_count,0'));
    expect(reportCsv(r), contains('inventory,'));
  });

  test('receipt pdf builds 80mm and a4', () async {
    final sale = Sale(
      id: 's1',
      storeId: 'st',
      invoiceNumber: 'RVT/2026-27/000001',
      financialYear: '2026-27',
      invoiceSeries: 'RVT',
      subtotalPaise: 11800,
      itemDiscountPaise: 0,
      billDiscountPaise: 0,
      taxablePaise: 10000,
      cgstPaise: 900,
      sgstPaise: 900,
      igstPaise: 0,
      totalTaxPaise: 1800,
      roundOffPaise: 0,
      grandTotalPaise: 11800,
      paidPaise: 11800,
      paymentStatus: 'paid',
      saleStatus: 'completed',
      idempotencyKey: 'k1',
      supplyType: 'intra',
      createdAt: DateTime.utc(2027, 1, 1),
    );
    final item = const SaleItem(
      id: 'i1',
      saleId: 's1',
      productId: 'p1',
      productName: 'Demo Tea',
      sku: 'TEA-1',
      quantityMilli: 1000,
      unitPricePaise: 11800,
      discountPaise: 0,
      taxablePaise: 10000,
      rateBps: 1800,
      cgstPaise: 900,
      sgstPaise: 900,
      igstPaise: 0,
      lineTotalPaise: 11800,
    );
    final pay = Payment(
      id: 'pay1',
      saleId: 's1',
      method: 'upi',
      amountPaise: 11800,
      status: 'recorded',
      confirmationType: 'manual',
      createdAt: DateTime.utc(2027, 1, 1),
    );
    final receipt = ReceiptModel(
      store: null,
      sale: sale,
      items: [item],
      payments: [pay],
      changeDuePaise: 0,
    );
    final a = await buildReceiptPdf(receipt);
    final b = await buildReceiptPdf(receipt, a4: true);
    expect(String.fromCharCodes(a.take(4)), '%PDF');
    expect(String.fromCharCodes(b.take(4)), '%PDF');
    expect(a.length, greaterThan(1000));
  });
}
