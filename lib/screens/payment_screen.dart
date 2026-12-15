import 'package:flutter/material.dart';

import '../models/booking_model.dart';
import '../services/booking_service.dart';
import '../services/user_session_helper.dart';
import 'my_bookings_screen.dart';

/// Simulated payment methods supported by [PaymentScreen].
enum SimulatedPaymentMethod {
  card(
    title: 'Credit / Debit Card',
    subtitle: 'Visa •••• 3811 • Expires 09/29',
    icon: Icons.credit_card,
  ),
  digitalPay(
    title: 'Apple Pay / Google Pay',
    subtitle: 'Express biometric checkout',
    icon: Icons.phone_iphone,
  ),
  smartWallet(
    title: 'Smart Wallet',
    subtitle: 'Prepaid parking credits • Instant pay',
    icon: Icons.account_balance_wallet_outlined,
  );

  final String title;
  final String subtitle;
  final IconData icon;

  const SimulatedPaymentMethod({
    required this.title,
    required this.subtitle,
    required this.icon,
  });
}

/// Material 3 checkout screen displaying the booking summary, simulated payment
/// options, and executing reservation persistence via [BookingService].
class PaymentScreen extends StatefulWidget {
  /// Target parking spot identifier (for example, `A01`).
  final String spotId;

  /// Human-readable spot name.
  final String spotName;

  /// Target parking lot identifier (for example, `lot_01`).
  final String lotId;

  /// Zone and physical spot type subtitle.
  final String zoneAndType;

  /// Validated vehicle license plate number.
  final String plateNumber;

  /// Selected parking duration in whole hours.
  final int durationHours;

  /// Hourly parking rate.
  final double hourlyRate;

  /// Total calculated checkout amount.
  final double totalAmount;

  /// Optional injected [BookingService] for unit/widget testing.
  final BookingService? bookingService;

  /// Optional UID resolver override for testing.
  final Future<String> Function()? userIdResolver;

  /// Creates a [PaymentScreen].
  const PaymentScreen({
    super.key,
    required this.spotId,
    required this.spotName,
    required this.lotId,
    required this.zoneAndType,
    required this.plateNumber,
    required this.durationHours,
    required this.hourlyRate,
    required this.totalAmount,
    this.bookingService,
    this.userIdResolver,
  });

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen> {
  SimulatedPaymentMethod _selectedMethod = SimulatedPaymentMethod.card;
  bool _isProcessing = false;

  Future<void> _confirmAndPay() async {
    if (_isProcessing) {
      return;
    }

    setState(() {
      _isProcessing = true;
    });

    try {
      // Brief simulated payment gateway delay for visual feedback.
      await Future<void>.delayed(const Duration(milliseconds: 650));

      final uid = await (widget.userIdResolver?.call() ??
          UserSessionHelper.ensureUserId());

      final nowUtc = DateTime.now().toUtc();
      final endUtc = nowUtc.add(Duration(hours: widget.durationHours));
      final service = widget.bookingService ?? BookingService();

      await service.createBooking(
        userId: uid,
        lotId: widget.lotId,
        slotId: widget.spotId,
        startTime: nowUtc,
        endTime: endUtc,
        totalPrice: widget.totalAmount,
        pricePerHour: widget.hourlyRate,
        paymentStatus: PaymentStatus.paid,
        plateNumber: widget.plateNumber,
        paymentMethod: _selectedMethod.title,
      );

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Payment confirmed! Spot ${widget.spotId} reserved.',
          ),
        ),
      );

      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => MyBookingsScreen(initialUserId: uid),
        ),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isProcessing = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Booking failed: $error'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final durationLabel = widget.durationHours == 1
        ? '1 Hour'
        : '${widget.durationHours} Hours';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Checkout & Payment'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Card(
              elevation: 0,
              color: colorScheme.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(color: colorScheme.outlineVariant),
              ),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.receipt_long, color: colorScheme.primary),
                        const SizedBox(width: 8),
                        Text(
                          'Booking Summary',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    _SummaryRow(
                      label: 'Spot ID',
                      value: '${widget.spotId} (${widget.zoneAndType})',
                    ),
                    const Divider(height: 18),
                    _SummaryRow(
                      label: 'License Plate',
                      value: widget.plateNumber,
                    ),
                    const Divider(height: 18),
                    _SummaryRow(
                      label: 'Duration',
                      value: durationLabel,
                    ),
                    const Divider(height: 18),
                    _SummaryRow(
                      label: 'Hourly Rate',
                      value: '₺${widget.hourlyRate.toStringAsFixed(2)}/hr',
                    ),
                    const Divider(height: 22),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Total Amount',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '₺${widget.totalAmount.toStringAsFixed(2)}',
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 22),
            Text(
              'Payment Method',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            ...SimulatedPaymentMethod.values.map((method) {
              final isSelected = _selectedMethod == method;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: _isProcessing
                      ? null
                      : () {
                          setState(() {
                            _selectedMethod = method;
                          });
                        },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? colorScheme.primaryContainer.withValues(alpha: 0.45)
                          : colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isSelected
                            ? colorScheme.primary
                            : colorScheme.outlineVariant,
                        width: isSelected ? 1.8 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: isSelected
                                ? colorScheme.primary
                                : colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            method.icon,
                            color: isSelected
                                ? colorScheme.onPrimary
                                : colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                method.title,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                method.subtitle,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          isSelected
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off,
                          color: isSelected
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
            const SizedBox(height: 8),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        child: FilledButton(
          onPressed: _isProcessing ? null : _confirmAndPay,
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(54),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          child: _isProcessing
              ? const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: Colors.white,
                      ),
                    ),
                    SizedBox(width: 12),
                    Text('Processing payment...'),
                  ],
                )
              : Text(
                  'Confirm & Pay • ₺${widget.totalAmount.toStringAsFixed(2)}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
        ),
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  final String label;
  final String value;

  const _SummaryRow({
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(width: 16),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}
