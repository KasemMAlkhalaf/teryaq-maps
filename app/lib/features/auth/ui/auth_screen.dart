import 'package:flutter/material.dart';

import '../../../core/syrian_phone.dart';
import '../data/auth_api.dart';
import '../data/auth_controller.dart';

/// Login / sign-up with a Syrian mobile number and password.
/// Pops with `true` once signed in.
class AuthScreen extends StatelessWidget {
  const AuthScreen({super.key, required this.auth});

  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('حسابك في ترياق'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'تسجيل الدخول'),
              Tab(text: 'حساب جديد'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _AuthForm(auth: auth, signUp: false),
            _AuthForm(auth: auth, signUp: true),
          ],
        ),
      ),
    );
  }
}

class _AuthForm extends StatefulWidget {
  const _AuthForm({required this.auth, required this.signUp});

  final AuthController auth;
  final bool signUp;

  @override
  State<_AuthForm> createState() => _AuthFormState();
}

class _AuthFormState extends State<_AuthForm> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  String? _error;
  Map<String, String> _fieldErrors = const {};

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _error = null;
      _fieldErrors = const {};
    });
    if (!_formKey.currentState!.validate()) return;

    setState(() => _busy = true);
    try {
      final phone = normalizeSyrianPhone(_phone.text)!;
      if (widget.signUp) {
        await widget.auth.register(
          name: _name.text.trim(),
          phone: phone,
          password: _password.text,
        );
      } else {
        await widget.auth.login(phone: phone, password: _password.text);
      }
      if (mounted) Navigator.pop(context, true);
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _fieldErrors = e.fieldErrors;
        // Show the general message only if no field displays it.
        _error = e.fieldErrors.isEmpty ? e.message : null;
      });
      _formKey.currentState!.validate();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Form(
            key: _formKey,
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    widget.signUp
                        ? 'أنشئ حسابك لتحفظ أماكنك وتقييماتك.'
                        : 'أهلاً بعودتك! سجّل دخولك برقم موبايلك.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 24),
                  if (widget.signUp) ...[
                    TextFormField(
                      controller: _name,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.name],
                      decoration: const InputDecoration(
                        labelText: 'الاسم',
                        prefixIcon: Icon(Icons.person_outline),
                        border: OutlineInputBorder(),
                      ),
                      validator: (v) {
                        if (_fieldErrors['name'] case final e?) return e;
                        final name = v?.trim() ?? '';
                        if (name.isEmpty) return 'الاسم مطلوب.';
                        if (name.length < 2) return 'الاسم قصير جدًا.';
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                  ],
                  TextFormField(
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.telephoneNumber],
                    textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(
                      labelText: 'رقم الموبايل',
                      hintText: '09XX XXX XXX',
                      hintTextDirection: TextDirection.ltr,
                      prefixIcon: Icon(Icons.phone_iphone),
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) {
                      if (_fieldErrors['phone'] case final e?) return e;
                      if (v == null || v.trim().isEmpty) {
                        return 'رقم الموبايل مطلوب.';
                      }
                      if (normalizeSyrianPhone(v) == null) {
                        return 'أدخل رقم موبايل سوري صحيح، مثل 0912345678.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _password,
                    obscureText: _obscure,
                    textInputAction: TextInputAction.done,
                    autofillHints: [
                      widget.signUp
                          ? AutofillHints.newPassword
                          : AutofillHints.password,
                    ],
                    onFieldSubmitted: (_) => _busy ? null : _submit(),
                    decoration: InputDecoration(
                      labelText: 'كلمة المرور',
                      helperText: widget.signUp
                          ? '8 أحرف على الأقل، فيها أحرف وأرقام.'
                          : null,
                      prefixIcon: const Icon(Icons.lock_outline),
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        tooltip: _obscure
                            ? 'إظهار كلمة المرور'
                            : 'إخفاء كلمة المرور',
                        icon: Icon(
                          _obscure ? Icons.visibility : Icons.visibility_off,
                        ),
                        onPressed: () => setState(() => _obscure = !_obscure),
                      ),
                    ),
                    validator: (v) {
                      if (_fieldErrors['password'] case final e?) return e;
                      final p = v ?? '';
                      if (p.isEmpty) return 'كلمة المرور مطلوبة.';
                      if (!widget.signUp) return null;
                      if (p.length < 8) {
                        return 'كلمة المرور يجب أن تكون 8 أحرف على الأقل.';
                      }
                      if (!RegExp(r'\p{L}', unicode: true).hasMatch(p) ||
                          !RegExp(r'\d').hasMatch(p)) {
                        return 'كلمة المرور يجب أن تحتوي على أحرف وأرقام معًا.';
                      }
                      return null;
                    },
                  ),
                  if (_error case final error?) ...[
                    const SizedBox(height: 16),
                    Text(
                      error,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ],
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                    child: _busy
                        ? const SizedBox.square(
                            dimension: 22,
                            child: CircularProgressIndicator(strokeWidth: 2.5),
                          )
                        : Text(widget.signUp ? 'إنشاء الحساب' : 'دخول'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
