import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Preferencias locales del dispositivo (no son datos financieros: no se cifran ni se envían).
class AppSettings {
  const AppSettings({this.themeMode = ThemeMode.system, this.roundAmounts = false, this.biometricUnlock = false, this.autoLockSeconds = 60, this.fontScale = 1.0, this.pdfTemplate = 'classic'});
  final ThemeMode themeMode;
  final bool roundAmounts;
  final bool biometricUnlock;

  /// Segundos fuera de la app antes de pedir la clave de nuevo. 0 = al salir; -1 = nunca.
  final int autoLockSeconds;

  /// Tamaño del texto de la app (se multiplica por el tamaño de fuente del sistema). 1.0 = normal.
  final double fontScale;

  /// Última plantilla usada para los PDF de Negocio (nombre de PdfTemplate).
  final String pdfTemplate;

  AppSettings copyWith({ThemeMode? themeMode, bool? roundAmounts, bool? biometricUnlock, int? autoLockSeconds, double? fontScale, String? pdfTemplate}) => AppSettings(
        themeMode: themeMode ?? this.themeMode,
        roundAmounts: roundAmounts ?? this.roundAmounts,
        biometricUnlock: biometricUnlock ?? this.biometricUnlock,
        autoLockSeconds: autoLockSeconds ?? this.autoLockSeconds,
        fontScale: fontScale ?? this.fontScale,
        pdfTemplate: pdfTemplate ?? this.pdfTemplate,
      );
}

const minFontScale = 0.8;
const maxFontScale = 1.3;

final sharedPrefsProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError('Se inyecta en main()'));

class SettingsNotifier extends Notifier<AppSettings> {
  late SharedPreferences _p;

  @override
  AppSettings build() {
    _p = ref.watch(sharedPrefsProvider);
    return AppSettings(
      themeMode: ThemeMode.values.byName(_p.getString('themeMode') ?? 'system'),
      roundAmounts: _p.getBool('roundAmounts') ?? false,
      biometricUnlock: _p.getBool('biometricUnlock') ?? false,
      autoLockSeconds: _p.getInt('autoLockSeconds') ?? 60,
      fontScale: (_p.getDouble('fontScale') ?? 1.0).clamp(minFontScale, maxFontScale),
      pdfTemplate: _p.getString('pdfTemplate') ?? 'classic',
    );
  }

  Future<void> setThemeMode(ThemeMode m) async {
    state = state.copyWith(themeMode: m);
    await _p.setString('themeMode', m.name);
  }

  Future<void> setRoundAmounts(bool v) async {
    state = state.copyWith(roundAmounts: v);
    await _p.setBool('roundAmounts', v);
  }

  Future<void> setBiometricUnlock(bool v) async {
    state = state.copyWith(biometricUnlock: v);
    await _p.setBool('biometricUnlock', v);
  }

  Future<void> setFontScale(double v) async {
    final c = v.clamp(minFontScale, maxFontScale);
    state = state.copyWith(fontScale: c);
    await _p.setDouble('fontScale', c);
  }

  Future<void> setPdfTemplate(String name) async {
    state = state.copyWith(pdfTemplate: name);
    await _p.setString('pdfTemplate', name);
  }

  Future<void> setAutoLockSeconds(int s) async {
    state = state.copyWith(autoLockSeconds: s);
    await _p.setInt('autoLockSeconds', s);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);
