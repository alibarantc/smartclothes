import 'package:flutter/material.dart';
import 'package:smartclothes/core/constants/app_constants.dart';
import 'package:smartclothes/core/services/firebase/firestore_service.dart';
import 'package:smartclothes/core/widgets/smart_button.dart';
import 'package:smartclothes/core/widgets/smart_card.dart';
import 'package:smartclothes/core/widgets/smart_text_field.dart';
import 'package:smartclothes/features/account/services/account_data_eraser.dart';
import 'package:smartclothes/features/auth/models/auth_result.dart';
import 'package:smartclothes/features/auth/services/auth_service.dart';
import 'package:smartclothes/features/wardrobe/services/wardrobe_image_store.dart';

/// Deletes the account with the user's password. Injected in tests.
typedef DeleteAccountAction = Future<AuthResult> Function(String password);

/// "Hesabı Sil": lets a signed-in user permanently delete their account and
/// all of their data from inside the app (App Store 5.1.1(v), Google Play).
class DeleteAccountScreen extends StatefulWidget {
  const DeleteAccountScreen({super.key, this.deleteAccount});

  final DeleteAccountAction? deleteAccount;

  @override
  State<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

/// The real deletion: cloud data and photos, then the account, then what
/// this device kept for the account.
Future<AuthResult> deleteSignedInAccount(String password) async {
  final auth = AuthService.instance;
  final uid = auth.currentUser?.uid;
  final result = await auth.deleteAccount(
    password: password,
    eraseData: (uid) {
      final firestore = FirestoreService.instance;
      if (firestore == null) {
        throw StateError('Firestore kullanılamıyor.');
      }
      return AccountDataEraser(
        firestore: firestore,
        images: WardrobeImageStoreFactory.forCurrentSession(authService: auth),
      ).eraseCloudData(uid);
    },
  );
  if (result.isSuccess && uid != null) await eraseLocalAccountData(uid);
  return result;
}

class _DeleteAccountScreenState extends State<DeleteAccountScreen> {
  final _password = TextEditingController();
  bool _understood = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _password.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  bool get _canSubmit => !_busy && _understood && _password.text.isNotEmpty;

  Future<void> _submit() async {
    if (!_canSubmit) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    final action = widget.deleteAccount ?? deleteSignedInAccount;
    final result = await action(_password.text);
    if (!mounted) return;
    if (result.isSuccess) {
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).popUntil((route) => route.isFirst);
      messenger.showSnackBar(const SnackBar(
        content: Text('Hesabın ve tüm verilerin silindi.'),
      ));
      return;
    }
    setState(() {
      _busy = false;
      _error = result.errorMessage ?? 'Hesap silinemedi. Tekrar dene.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Hesabı Sil')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(AppSpacing.md),
            children: [
              SmartCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.warning_amber_rounded, color: colors.error),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            'Bu işlem geri alınamaz',
                            style: theme.textTheme.titleMedium
                                ?.copyWith(color: colors.error),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    const Text(
                        'Hesabınla birlikte kalıcı olarak silinecekler:'),
                    const SizedBox(height: AppSpacing.xs),
                    for (final line in const [
                      'Dolabındaki tüm kıyafetler ve fotoğrafları',
                      'Kaydettiğin ve favori kombinler',
                      'Kullanım geçmişi ve istatistikler',
                      'Stil Kutusu, alışveriş listesi, satın almalar ve bütçeler',
                      'Bu cihazdaki tercihlerin ve ayarların',
                    ])
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text('• $line'),
                      ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      'Demo modundaki veriler hesabına bağlı değildir ve '
                      'etkilenmez.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              SmartTextField(
                key: const ValueKey('delete-account-password'),
                controller: _password,
                label: 'Şifren',
                hintText: 'Onaylamak için şifreni gir',
                prefixIcon: const Icon(Icons.lock_outline_rounded),
                isPassword: true,
                enabled: !_busy,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: AppSpacing.sm),
              CheckboxListTile(
                key: const ValueKey('delete-account-confirm'),
                value: _understood,
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _understood = value ?? false),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text(
                    'Hesabımın ve verilerimin kalıcı olarak silineceğini '
                    'anlıyorum.'),
              ),
              if (_error != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  _error!,
                  key: const ValueKey('delete-account-error'),
                  style: TextStyle(color: colors.error),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              SmartButton(
                key: const ValueKey('delete-account-submit'),
                text: 'Hesabımı Kalıcı Olarak Sil',
                icon: Icons.delete_forever_outlined,
                isLoading: _busy,
                isDisabled: !_canSubmit,
                onPressed: _submit,
              ),
              const SizedBox(height: AppSpacing.sm),
              SmartButton(
                text: 'Vazgeç',
                variant: SmartButtonVariant.text,
                isDisabled: _busy,
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
