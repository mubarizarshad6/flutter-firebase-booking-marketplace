import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/models.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

/// Email and password sign-in for Firebase mode. New users pick a role; pros
/// then create their profile and connect Stripe before they can be booked.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  bool _creating = false;
  Role _role = Role.customer;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final auth = FirebaseAuth.instance;
    try {
      if (_creating) {
        final cred = await auth.createUserWithEmailAndPassword(email: _email.text.trim(), password: _password.text);
        await FirebaseFirestore.instance.doc('users/${cred.user!.uid}').set({'displayName': _name.text.trim(), 'role': _role.name});
      } else {
        await auth.signInWithEmailAndPassword(email: _email.text.trim(), password: _password.text);
      }
    } on FirebaseAuthException catch (e) {
      setState(
        () => _error = switch (e.code) {
          'invalid-credential' || 'wrong-password' || 'user-not-found' => 'Email or password is not right.',
          'email-already-in-use' => 'That email already has an account. Sign in instead.',
          'weak-password' => 'Use at least 8 characters.',
          _ => e.message ?? 'Could not sign in.',
        },
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Constrained(
        maxWidth: 460,
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 32),
            Text('Handy', style: context.text.displaySmall?.copyWith(color: context.scheme.primary)),
            const SizedBox(height: 6),
            Text('Book trusted local pros. Pay only when the job is done.', style: context.text.bodyLarge),
            const SizedBox(height: 28),
            if (_error != null) ...[NoteBox(icon: Icons.error_outline, title: _error!, tone: NoteTone.danger), const SizedBox(height: 16)],
            if (_creating) ...[
              TextField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Your name'),
                textCapitalization: TextCapitalization.words,
              ),
              const SizedBox(height: 12),
              SegmentedButton<Role>(
                segments: const [
                  ButtonSegment(value: Role.customer, label: Text('I need help')),
                  ButtonSegment(value: Role.pro, label: Text("I'm a pro")),
                ],
                selected: {_role},
                onSelectionChanged: (s) => setState(() => _role = s.first),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _email,
              decoration: const InputDecoration(labelText: 'Email'),
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              decoration: const InputDecoration(labelText: 'Password'),
              obscureText: true,
              autofillHints: const [AutofillHints.password],
            ),
            const SizedBox(height: 20),
            FilledButton(onPressed: _busy ? null : _submit, child: Text(_creating ? 'Create account' : 'Sign in')),
            TextButton(
              onPressed: () => setState(() => _creating = !_creating),
              child: Text(_creating ? 'I already have an account' : 'New here? Create an account'),
            ),
          ],
        ),
      ),
    ),
  );
}
