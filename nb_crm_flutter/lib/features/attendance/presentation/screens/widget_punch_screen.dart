import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../../../core/network/dio_client.dart';
import '../../../../core/services/widget_sync_service.dart';
import '../../../../core/storage/secure_storage_service.dart';
import '../../data/attendance_repository.dart';
import '../geofenced_punch_service.dart';

enum _WidgetPunchPhase {
  running,
  success,
  needsLogin,
  error,
}

/// Transparent overlay screen hosted by Android's `WidgetPunchActivity` when
/// the user taps "Punch In Now" / "Punch Out Now" on the home-screen widget.
///
/// Immediately checks the stored session, prompts Biometric/PIN, verifies GPS
/// and attendance zone, submits the punch, updates the widget, and closes.
class WidgetPunchScreen extends StatefulWidget {
  const WidgetPunchScreen({super.key});

  @override
  State<WidgetPunchScreen> createState() => _WidgetPunchScreenState();
}

class _WidgetPunchScreenState extends State<WidgetPunchScreen> {
  static const _channel = MethodChannel('nb_crm/widget_punch');

  _WidgetPunchPhase _phase = _WidgetPunchPhase.running;
  String _statusText = 'Checking session…';
  String? _employeeName;
  String? _employeeCode;
  String? _resultHeadline;
  String? _resultSubtext;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _runPunchFlow());
  }

  String _todayYmdIst() {
    final ist = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
    return DateFormat('yyyy-MM-dd').format(ist);
  }

  String _formatTime(String? iso) {
    if (iso == null || iso.isEmpty) return '';
    try {
      final dt = DateTime.parse(iso).toLocal();
      return DateFormat('hh:mm a').format(dt);
    } catch (_) {
      return '';
    }
  }

  Future<void> _closeOverlay() async {
    try {
      await _channel.invokeMethod('close');
    } catch (_) {
      if (mounted) Navigator.of(context).maybePop();
    }
  }

  Future<void> _openMainApp([String action = 'view']) async {
    try {
      await _channel.invokeMethod('openApp', {'action': action});
    } catch (_) {
      await _closeOverlay();
    }
  }

  Future<void> _runPunchFlow() async {
    if (!mounted) return;
    setState(() {
      _phase = _WidgetPunchPhase.running;
      _statusText = 'Checking session…';
      _resultHeadline = null;
      _resultSubtext = null;
    });

    try {
      final storage = SecureStorageService();
      final token = await storage.readToken();
      final sessionRaw = await storage.readSessionJson();

      int? employeeId;
      String employeeName = 'Employee';
      String? employeeCode;

      if (sessionRaw != null && sessionRaw.isNotEmpty) {
        try {
          final parsed = jsonDecode(sessionRaw);
          if (parsed is Map) {
            final empRaw = parsed['employeeId'] ??
                (parsed['user'] is Map ? (parsed['user'] as Map)['employeeId'] : null);
            if (empRaw is num) {
              employeeId = empRaw.toInt();
            } else if (empRaw != null) {
              employeeId = int.tryParse(empRaw.toString());
            }
            final nameRaw = parsed['name'] ??
                parsed['fullName'] ??
                (parsed['user'] is Map ? (parsed['user'] as Map)['name'] : null);
            if (nameRaw != null && nameRaw.toString().trim().isNotEmpty) {
              employeeName = nameRaw.toString().trim();
            }
            final codeRaw = parsed['employeeCode'] ??
                (parsed['user'] is Map ? (parsed['user'] as Map)['employeeCode'] : null);
            if (codeRaw != null && codeRaw.toString().trim().isNotEmpty) {
              employeeCode = codeRaw.toString().trim();
            }
          }
        } catch (_) {}
      }

      if (token == null || token.isEmpty || employeeId == null) {
        if (!mounted) return;
        setState(() {
          _phase = _WidgetPunchPhase.needsLogin;
          _resultHeadline = 'Sign In Required';
          _resultSubtext = 'Please sign in to NB CRM to punch from the widget.';
        });
        return;
      }

      if (!mounted) return;
      setState(() {
        _employeeName = employeeName;
        _employeeCode = employeeCode;
      });

      final dio = context.read<DioClient>();
      final attendanceRepo = context.read<AttendanceRepository>();
      final punchService = GeofencedPunchService(dio, storage: storage);
      await punchService.executeWidgetPunch(
        context,
        employeeId,
        onStatus: (msg) {
          if (mounted) setState(() => _statusText = msg);
        },
      );

      // Refresh today's attendance and sync the home-screen widget immediately.
      String headline = 'Punch Registered!';
      String subtext = 'Your attendance has been recorded.';
      try {
        final day = await attendanceRepo.getMyDay(
              date: _todayYmdIst(),
            );
        final firstIn = day.summary.firstIn;
        final lastOut = day.summary.lastOut;
        await WidgetSyncService.syncAttendance(
          employeeName: employeeName,
          employeeCode: employeeCode,
          punchInIso: firstIn,
          punchOutIso: lastOut,
        );
        if (lastOut != null && lastOut.isNotEmpty && lastOut != firstIn) {
          headline = 'Punched Out';
          subtext = 'Recorded at ${_formatTime(lastOut)}';
        } else if (firstIn != null && firstIn.isNotEmpty) {
          headline = 'Punched In';
          subtext = 'Recorded at ${_formatTime(firstIn)}';
        }
      } catch (_) {}

      if (!mounted) return;
      setState(() {
        _phase = _WidgetPunchPhase.success;
        _resultHeadline = headline;
        _resultSubtext = subtext;
      });

      await Future<void>.delayed(const Duration(milliseconds: 1300));
      if (mounted) {
        await _closeOverlay();
      }
    } catch (e) {
      if (!mounted) return;
      final cleanMsg = e.toString().replaceAll('Exception: ', '').trim();
      setState(() {
        _phase = _WidgetPunchPhase.error;
        _resultHeadline = 'Punch Failed';
        _resultSubtext = cleanMsg.isNotEmpty ? cleanMsg : 'Unable to complete punch.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1C1917) : Colors.white;
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textMuted = isDark ? Colors.white70 : const Color(0xFF64748B);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeOverlay();
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _phase == _WidgetPunchPhase.running ? null : _closeOverlay,
          child: Center(
            child: GestureDetector(
              onTap: () {}, // Prevent tap-through on card
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 360),
                  child: Material(
                    color: cardBg,
                    elevation: 16,
                    borderRadius: BorderRadius.circular(20),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_employeeName != null) ...[
                            Text(
                              _employeeCode != null && _employeeCode!.isNotEmpty
                                  ? '$_employeeName · #$_employeeCode'
                                  : _employeeName!,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: textMuted,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 12),
                          ],
                          if (_phase == _WidgetPunchPhase.running) ...[
                            const SizedBox(
                              width: 40,
                              height: 40,
                              child: CircularProgressIndicator(strokeWidth: 3),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              _statusText,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: textPrimary,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Quick Widget Punch',
                              style: TextStyle(fontSize: 11.5, color: textMuted),
                            ),
                          ] else if (_phase == _WidgetPunchPhase.success) ...[
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: const Color(0xFF16A34A).withValues(alpha: 0.14),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.check_rounded,
                                color: Color(0xFF16A34A),
                                size: 28,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _resultHeadline ?? 'Success',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: textPrimary,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _resultSubtext ?? '',
                              style: TextStyle(fontSize: 13, color: textMuted),
                              textAlign: TextAlign.center,
                            ),
                          ] else ...[
                            Container(
                              width: 46,
                              height: 46,
                              decoration: BoxDecoration(
                                color: (_phase == _WidgetPunchPhase.needsLogin
                                        ? const Color(0xFF2563EB)
                                        : const Color(0xFFDC2626))
                                    .withValues(alpha: 0.12),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                _phase == _WidgetPunchPhase.needsLogin
                                    ? Icons.lock_outline_rounded
                                    : Icons.error_outline_rounded,
                                color: _phase == _WidgetPunchPhase.needsLogin
                                    ? const Color(0xFF2563EB)
                                    : const Color(0xFFDC2626),
                                size: 25,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _resultHeadline ?? 'Action Needed',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: textPrimary,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _resultSubtext ?? '',
                              style: TextStyle(fontSize: 12.5, color: textMuted),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              alignment: WrapAlignment.center,
                              children: [
                                TextButton(
                                  onPressed: _closeOverlay,
                                  child: const Text('Close'),
                                ),
                                if (_phase == _WidgetPunchPhase.error)
                                  OutlinedButton(
                                    onPressed: _runPunchFlow,
                                    child: const Text('Retry'),
                                  ),
                                FilledButton(
                                  onPressed: () => _openMainApp(
                                    _phase == _WidgetPunchPhase.needsLogin ? 'login' : 'view',
                                  ),
                                  child: Text(
                                    _phase == _WidgetPunchPhase.needsLogin
                                        ? 'Open CRM'
                                        : 'Open Attendance',
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
