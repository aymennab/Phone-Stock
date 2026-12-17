import 'package:material_ui/material_ui.dart';

import '../../../core/network/server_api.dart';
import '../data/auth_repository.dart';
import '../domain/auth_validators.dart';

class AuthPage extends StatefulWidget {
  const AuthPage({super.key, required this.repository});

  final AuthRepository repository;

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _serverUrl = TextEditingController(text: ServerApi.defaultBaseUrl);
  final _bootstrapCode = TextEditingController();
  final _invitationToken = TextEditingController();
  bool _register = false;
  bool _loading = false;
  String? _message;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _serverUrl.dispose();
    _bootstrapCode.dispose();
    _invitationToken.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _loadServerAddress();
  }

  Future<void> _loadServerAddress() async {
    final value = await widget.repository.api.baseUrl;
    if (mounted) _serverUrl.text = value;
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _message = null;
    });

    try {
      await widget.repository.api.setBaseUrl(_serverUrl.text);
      if (_register) {
        await widget.repository.signUp(
          email: _email.text.trim(),
          password: _password.text,
          bootstrapCode: _bootstrapCode.text,
          invitationToken: _invitationToken.text,
        );
      } else {
        await widget.repository.signIn(
          email: _email.text.trim(),
          password: _password.text,
        );
      }
    } catch (error) {
      _message = 'تعذر الاتصال أو إكمال العملية: $error';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _resetPassword() async {
    if (_email.text.trim().isEmpty) {
      setState(() => _message = 'أدخل البريد الإلكتروني أولاً');
      return;
    }
    setState(() {
      _loading = true;
      _message = null;
    });
    try {
      await widget.repository.resetPassword(_email.text.trim());
      _message = 'استخدم أمر إعادة تعيين كلمة المرور على كمبيوتر الخادم.';
    } catch (error) {
      _message = 'تعذر إرسال الاستعادة: $error';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_register ? 'إنشاء حساب' : 'تسجيل الدخول')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(Icons.storefront_outlined, size: 72),
                    const SizedBox(height: 24),
                    TextFormField(
                      controller: _serverUrl,
                      keyboardType: TextInputType.url,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(
                        labelText: 'عنوان خادم PhoneStock',
                        hintText: 'http://عنوان-الكمبيوتر:8000',
                      ),
                      validator: (value) {
                        final uri = Uri.tryParse((value ?? '').trim());
                        if (uri == null ||
                            !uri.hasAuthority ||
                            !{'http', 'https'}.contains(uri.scheme)) {
                          return 'أدخل عنوان الخادم الذي يظهر بعد تشغيله على الكمبيوتر';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const ValueKey('emailField'),
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(
                        labelText: 'البريد الإلكتروني',
                      ),
                      validator: AuthValidators.email,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: const ValueKey('passwordField'),
                      controller: _password,
                      obscureText: true,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(
                        labelText: 'كلمة المرور',
                      ),
                      validator: AuthValidators.password,
                    ),
                    if (_register) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _bootstrapCode,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'رمز إعداد أول مسؤول (للمالك فقط)',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _invitationToken,
                        textDirection: TextDirection.ltr,
                        decoration: const InputDecoration(
                          labelText: 'رمز دعوة المتجر (للعضو الثاني)',
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _loading ? null : _submit,
                      child: _loading
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(_register ? 'إنشاء الحساب' : 'دخول'),
                    ),
                    TextButton(
                      onPressed: _loading ? null : _resetPassword,
                      child: const Text('نسيت كلمة المرور؟'),
                    ),
                    TextButton(
                      onPressed: _loading
                          ? null
                          : () => setState(() => _register = !_register),
                      child: Text(
                        _register ? 'لديك حساب؟ تسجيل الدخول' : 'حساب جديد',
                      ),
                    ),
                    if (_message != null) ...[
                      const SizedBox(height: 12),
                      Text(_message!, textAlign: TextAlign.center),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
