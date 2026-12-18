import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/app_config.dart';
import '../../config/app_theme.dart';
import '../../config/indian_mobile.dart';
import '../../models/app_account.dart';
import '../../models/cafe_profile.dart';
import '../../providers/account_status_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/owner_notifications_provider.dart';
import '../../providers/providers.dart';
import '../../providers/queue_provider.dart';
import '../auth/widgets/otp_code_step.dart';
import '../settings/widgets/support_contacts.dart';
import '../widgets/qe_ui.dart';
import '../widgets/shared.dart';
import 'widgets/profile_skeleton.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileAsync = ref.watch(profileProvider);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppTheme.cream,
        body: profileAsync.when(
          loading: () => const ProfileSkeleton(),
          error: (_, _) => _ProfileError(onRetry: () => ref.invalidate(profileProvider)),
          data: (profile) => _ProfileBody(profile: profile),
        ),
        bottomNavigationBar: BottomNav(currentIndex: 4),
      ),
    );
  }
}

/// "+91 98765 43210" for a 10-digit number; anything else as saved.
String _displayPhone(String phone) {
  final digits = IndianMobile.localDigits(phone);
  if (digits.length != IndianMobile.length) return phone;
  return '+91 ${digits.substring(0, 5)} ${digits.substring(5)}';
}

// ── Body ─────────────────────────────────────────────────────────────────────

class _ProfileBody extends ConsumerStatefulWidget {
  final CafeProfile profile;
  const _ProfileBody({required this.profile});

  @override
  ConsumerState<_ProfileBody> createState() => _ProfileBodyState();
}

class _ProfileBodyState extends ConsumerState<_ProfileBody> {
  bool _uploading = false;

  /// True while the delete account request runs, so it cannot be started twice.
  bool _deletingAccount = false;

  // ── Logo ──────────────────────────────────────────────────────────────────

  void _showLogoOptions() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => _LogoOptionsSheet(
        onGallery: () async {
          Navigator.of(sheetCtx).pop();
          await Future.delayed(const Duration(milliseconds: 300));
          if (mounted) _pickLogo(ImageSource.gallery);
        },
        onCamera: () async {
          Navigator.of(sheetCtx).pop();
          await Future.delayed(const Duration(milliseconds: 300));
          if (mounted) _pickLogo(ImageSource.camera);
        },
        onRemove: widget.profile.logoUrl != null
            ? () async {
                Navigator.of(sheetCtx).pop();
                await Future.delayed(const Duration(milliseconds: 200));
                if (mounted) _deleteLogo();
              }
            : null,
      ),
    );
  }

  Future<void> _pickLogo(ImageSource source) async {
    final picker = ImagePicker();
    final image = await picker.pickImage(source: source, imageQuality: 85, maxWidth: 512, maxHeight: 512);
    if (image == null) return;
    setState(() => _uploading = true);
    try {
      await ref.read(apiServiceProvider).uploadLogo(image);
      PaintingBinding.instance.imageCache.clear();
      ref.invalidate(profileProvider);
      if (!mounted) return;
      AppSnackBar.success(context, 'Logo updated successfully');
    } catch (e) {
      if (!mounted) return;
      AppSnackBar.error(context, 'Upload failed. Please try again.');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _deleteLogo() async {
    setState(() => _uploading = true);
    try {
      await ref.read(apiServiceProvider).deleteLogo();
      PaintingBinding.instance.imageCache.clear();
      ref.invalidate(profileProvider);
      if (!mounted) return;
      AppSnackBar.success(context, 'Logo removed');
    } catch (e) {
      if (!mounted) return;
      AppSnackBar.error(context, 'Failed to remove logo. Please try again.');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  // ── Edit cafe details ─────────────────────────────────────────────────────

  /// Saves one profile field; on failure shows a toast and rethrows so the dialog stays open.
  Future<void> _saveField(Future<void> Function() request, String savedMessage) async {
    try {
      await request();
      ref.invalidate(profileProvider);
      if (mounted) AppSnackBar.success(context, savedMessage);
    } catch (_) {
      if (mounted) AppSnackBar.error(context, 'Update failed. Please try again.');
      rethrow;
    }
  }

  Future<void> _openEditor(_EditField field) => qeShowModal<void>(
        context,
        scrim: 0.6,
        builder: (_) => _EditFieldDialog(field: field),
      );

  void _editName() => _openEditor(_EditField(
        label: 'Cafe Name',
        initialValue: widget.profile.name,
        maxLength: 150,
        onSave: (value) => _saveField(
          () => ref.read(apiServiceProvider).updateProfile(name: value),
          'Cafe name updated',
        ),
      ));

  void _editPhone() => _openEditor(_EditField(
        label: 'Mobile Number',
        // Older entries may hold +91, spaces or an 11-digit typo; the field shows the 10 digits.
        initialValue: IndianMobile.localDigits(widget.profile.phone ?? ''),
        keyboardType: TextInputType.number,
        inputFormatters: IndianMobile.inputFormatters,
        prefix: IndianMobile.prefix.trim(),
        hintText: '98765 43210',
        validator: IndianMobile.validateContact,
        onSave: (value) => _saveField(
          () => ref.read(apiServiceProvider).updateProfile(phone: value),
          value.isEmpty ? 'Phone removed' : 'Phone updated',
        ),
      ));

  void _editAddress() => _openEditor(_EditField(
        label: 'Cafe Address',
        initialValue: widget.profile.address ?? '',
        keyboardType: TextInputType.multiline,
        maxLines: 3,
        maxLength: 500,
        hintText: '123 Main St, City',
        onSave: (value) => _saveField(
          () => ref.read(apiServiceProvider).updateProfile(address: value),
          value.isEmpty ? 'Address removed' : 'Address updated',
        ),
      ));

  // ── Account ───────────────────────────────────────────────────────────────

  /// Support contacts from Settings, or the ones the login answer brought.
  void _showHelp(Map<String, dynamic> support) {
    qeShowModal<void>(
      context,
      scrim: 0.6,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const QeModalHeader(title: 'Help & Support'),
          Text(
            'Need assistance with table flow, QR standees, or notifications? Reach our support team using the contacts below.',
            style: AppTheme.sans(13, color: AppTheme.body).copyWith(height: 1.625),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            decoration: BoxDecoration(
              color: AppTheme.cream,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.border),
            ),
            child: support.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text('Support contacts are not available right now. Please try again later.',
                        style: AppTheme.sans(12.5, color: AppTheme.body)),
                  )
                : SupportContactList(support: support),
          ),
          const SizedBox(height: 16),
          QeButton(
            label: 'Close',
            size: QeSize.md,
            fullWidth: true,
            onPressed: () => Navigator.of(ctx).pop(),
          ),
        ],
      ),
    );
  }

  /// Opens a public legal page of the website (served by the same host as the API).
  Future<void> _openLegal(String path) async {
    final uri = Uri.parse('${AppConfig.uploadsBaseUrl}$path');
    var opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // reported below
    }
    if (!opened && mounted) AppSnackBar.error(context, 'Could not open the page. Please try again.');
  }

  Future<void> _logout() async {
    final confirmed = await qeConfirm(
      context,
      title: 'Sign Out of QueueEasy?',
      message: 'You will be signed out of ${widget.profile.name}. You can sign back in anytime with a WhatsApp code.',
      confirmLabel: 'Sign Out',
      icon: LucideIcons.logOut,
    );
    // A normal sign-out also stops push alerts to this phone and ends the session on every phone.
    if (confirmed && mounted) {
      await ref.read(authProvider.notifier).logout(cleanupPushDevice: ref.read(appAccountProvider).getsPushAlerts, endServerSession: true);
    }
  }

  /// Sends a code to the owner's mobile, asks for it, deletes the account, then signs out locally.
  Future<void> _deleteAccount() async {
    final api = ref.read(apiServiceProvider);
    setState(() => _deletingAccount = true);
    try {
      try {
        await api.sendAccountDeletionCode();
      } catch (e) {
        // 429: a code was sent less than a minute ago and still works.
        if (readRetryAfterSeconds(e) == null) rethrow;
      }
      if (!mounted) return;
      // No spinner on the button while the owner types the code.
      setState(() => _deletingAccount = false);
      final otp = await qeShowModal<String>(context, builder: (_) => const _DeleteAccountDialog());
      if (otp == null || !mounted) return;

      setState(() => _deletingAccount = true);
      await api.deleteAccount(otp: otp);
      if (!mounted) return;
      // The account no longer exists, so no push-token revoke with the deleted token.
      await ref.read(authProvider.notifier).logout(cleanupPushDevice: false);
    } catch (e) {
      if (!mounted) return;
      AppSnackBar.error(context, readAuthErrorMessage(e, 'Could not delete account. Please try again.'));
    } finally {
      if (mounted) setState(() => _deletingAccount = false);
    }
  }

  // ── Staff page ────────────────────────────────────────────────────────────

  /// A staff member's profile: who they are, their jobs, help and Sign Out. The cafe details,
  /// settings and Delete Account belong to the owner.
  Widget _staffBody(AppAccount account) {
    final profile = widget.profile;
    final unread = account.canManageQueue ? ref.watch(ownerUnreadCountProvider).valueOrNull ?? 0 : 0;
    final settingsSupport = ref.watch(settingsProvider).valueOrNull?.support;
    final support = (settingsSupport != null && settingsSupport.isNotEmpty) ? settingsSupport : ref.watch(supportDetailsProvider);

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _Hero(profile: profile, uploading: false, onLogoTap: null),
        Transform.translate(
          offset: const Offset(0, -20),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
            child: Column(children: [
              _ProfileCard(
                title: 'You',
                child: Column(children: [
                  _InfoRow(icon: LucideIcons.userRound, label: 'Name', value: account.name, onEdit: null, showEdit: false, first: true),
                  _InfoRow(icon: LucideIcons.briefcase, label: 'Your job', value: account.jobLabel, onEdit: null, showEdit: false),
                  _InfoRow(icon: LucideIcons.store, label: 'Cafe', value: profile.name, onEdit: null, showEdit: false, last: true),
                ]),
              ),
              const SizedBox(height: 16),
              _ProfileCard(
                title: 'Account',
                padding: const EdgeInsets.all(14),
                titlePadding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                child: Column(children: [
                  if (account.canManageQueue)
                    _AccountRow(icon: LucideIcons.bell, label: 'Notifications', badge: unread, onTap: () => context.push('/notifications')),
                  _AccountRow(icon: LucideIcons.headset, label: 'Help & Support', onTap: () => _showHelp(support)),
                  _AccountRow(icon: LucideIcons.shieldCheck, label: 'Privacy Policy', external: true, onTap: () => _openLegal('/privacy')),
                  _AccountRow(icon: LucideIcons.fileText, label: 'Terms & Conditions', external: true, onTap: () => _openLegal('/terms')),
                ]),
              ),
              const SizedBox(height: 16),
              QeButton(label: 'Sign Out', variant: QeVariant.secondary, size: QeSize.md, icon: LucideIcons.logOut, fullWidth: true, onPressed: _logout),
            ]),
          ),
        ),
      ],
    );
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(appAccountProvider);
    if (!account.isOwner) return _staffBody(account);
    final profile = widget.profile;
    final unread = ref.watch(ownerUnreadCountProvider).valueOrNull ?? 0;
    final settingsSupport = ref.watch(settingsProvider).valueOrNull?.support;
    final support = (settingsSupport != null && settingsSupport.isNotEmpty)
        ? settingsSupport
        : ref.watch(supportDetailsProvider);

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _Hero(profile: profile, uploading: _uploading, onLogoTap: _showLogoOptions),
        // Cards overlap the hero by 20px; the translate leaves that space at the bottom instead.
        Transform.translate(
          offset: const Offset(0, -20),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
            child: Column(children: [
              _ProfileCard(
                title: 'Cafe Information',
                child: Column(children: [
                  _InfoRow(
                    icon: LucideIcons.store,
                    label: 'Cafe Name',
                    value: profile.name,
                    onEdit: _uploading ? null : _editName,
                    first: true,
                  ),
                  _InfoRow(
                    icon: LucideIcons.phone,
                    label: 'Mobile Number',
                    value: profile.phone?.isNotEmpty == true ? _displayPhone(profile.phone!) : null,
                    placeholder: 'Add mobile number',
                    onEdit: _uploading ? null : _editPhone,
                  ),
                  _InfoRow(
                    icon: LucideIcons.mapPin,
                    label: 'Cafe Address',
                    value: profile.address?.isNotEmpty == true ? profile.address : null,
                    placeholder: 'Add cafe address',
                    onEdit: _uploading ? null : _editAddress,
                    last: true,
                  ),
                ]),
              ),
              const SizedBox(height: 16),
              _ProfileCard(
                title: 'Account',
                padding: const EdgeInsets.all(14),
                titlePadding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                child: Column(children: [
                  _AccountRow(icon: LucideIcons.settings2, label: 'Settings', onTap: () => context.push('/settings')),
                  _AccountRow(icon: LucideIcons.usersRound, label: 'Staff', onTap: () => context.push('/staff')),
                  _AccountRow(
                    icon: LucideIcons.bell,
                    label: 'Notifications',
                    badge: unread,
                    onTap: () => context.push('/notifications'),
                  ),
                  _AccountRow(icon: LucideIcons.headset, label: 'Help & Support', onTap: () => _showHelp(support)),
                  _AccountRow(
                    icon: LucideIcons.shieldCheck,
                    label: 'Privacy Policy',
                    external: true,
                    onTap: () => _openLegal('/privacy'),
                  ),
                  _AccountRow(
                    icon: LucideIcons.fileText,
                    label: 'Terms & Conditions',
                    external: true,
                    onTap: () => _openLegal('/terms'),
                  ),
                ]),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(AppTheme.cardRadius),
                  border: Border.all(color: const Color(0xCCE6D9CA)),
                ),
                child: Column(children: [
                  QeButton(
                    label: 'Sign Out',
                    variant: QeVariant.secondary,
                    size: QeSize.md,
                    icon: LucideIcons.logOut,
                    fullWidth: true,
                    onPressed: _logout,
                  ),
                  const SizedBox(height: 10),
                  QeButton(
                    label: 'Delete Account',
                    variant: QeVariant.destructive,
                    size: QeSize.md,
                    icon: LucideIcons.trash2,
                    fullWidth: true,
                    loading: _deletingAccount,
                    onPressed: _deleteAccount,
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ],
    );
  }
}

// ── Hero ─────────────────────────────────────────────────────────────────────

class _Hero extends StatelessWidget {
  final CafeProfile profile;
  final bool uploading;
  final VoidCallback? onLogoTap;
  const _Hero({required this.profile, required this.uploading, required this.onLogoTap});

  @override
  Widget build(BuildContext context) {
    final isPro = profile.plan == 'pro';
    return Container(
      decoration: const BoxDecoration(
        color: AppTheme.ink,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(AppTheme.heroRadius)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
          child: Column(children: [
            Text('Your Profile', style: AppTheme.serif(20, color: Colors.white)),
            const SizedBox(height: 16),
            _Avatar(logoUrl: profile.logoUrl, uploading: uploading, onCameraTap: onLogoTap),
            const SizedBox(height: 12),
            Text(profile.name,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.serif(20, color: Colors.white)),
            const SizedBox(height: 2),
            Text('@${profile.slug}',
                textAlign: TextAlign.center,
                style: AppTheme.sans(13, weight: FontWeight.w500, color: Colors.white.withValues(alpha: 0.75))),
            const SizedBox(height: 10),
            Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
              const _HeroBadge(
                icon: LucideIcons.badgeCheck,
                label: 'Verified Cafe',
                bg: Color(0x4D15803D),
                fg: Color(0xFFBBF7D0),
                border: Color(0x4D4ADE80),
              ),
              _HeroBadge(
                icon: isPro ? LucideIcons.crown : LucideIcons.sparkles,
                label: isPro ? 'Pro Plan' : 'Free Plan',
                bg: const Color(0x2EE2954B),
                fg: AppTheme.accentSoft,
                border: const Color(0x59E2954B),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// 64×64 rounded tile: the cafe logo if set, otherwise a coffee icon; small camera button to change it.
class _Avatar extends StatelessWidget {
  final String? logoUrl;
  final bool uploading;
  /// Null for staff: only the owner changes the logo, so no camera button shows.
  final VoidCallback? onCameraTap;
  const _Avatar({required this.logoUrl, required this.uploading, required this.onCameraTap});

  @override
  Widget build(BuildContext context) {
    const coffee = Center(child: Icon(LucideIcons.coffee, size: 32, color: AppTheme.amber));
    final Widget content = uploading
        ? const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.amber)))
        : logoUrl != null
            ? Image.network(logoUrl!, width: 60, height: 60, fit: BoxFit.cover, errorBuilder: (_, _, _) => coffee)
            : coffee;

    return Stack(clipBehavior: Clip.none, children: [
      Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          color: AppTheme.darkSurface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0x80E2954B), width: 2),
          boxShadow: const [
            BoxShadow(offset: Offset(0, 20), blurRadius: 25, spreadRadius: -5, color: Color(0x1A000000)),
            BoxShadow(offset: Offset(0, 8), blurRadius: 10, spreadRadius: -6, color: Color(0x1A000000)),
          ],
        ),
        child: ClipRRect(borderRadius: BorderRadius.circular(18), child: content),
      ),
      if (!uploading && onCameraTap != null)
        Positioned(
          right: -6,
          bottom: -6,
          child: Semantics(
            button: true,
            label: 'Change cafe logo',
            child: QePressable(
              scale: 0.9,
              onTap: onCameraTap,
              child: Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: AppTheme.amber,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppTheme.ink, width: 2),
                ),
                child: const Icon(LucideIcons.camera, size: 12, color: AppTheme.ink),
              ),
            ),
          ),
        ),
    ]);
  }
}

class _HeroBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color bg;
  final Color fg;
  final Color border;
  const _HeroBadge({required this.icon, required this.label, required this.bg, required this.fg, required this.border});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 14, color: fg),
        const SizedBox(width: 4),
        Text(label, style: AppTheme.sans(11, weight: FontWeight.w700, color: fg)),
      ]),
    );
  }
}

// ── Cards and rows ─────────────────────────────────────────────────────────────

class _ProfileCard extends StatelessWidget {
  final String title;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry titlePadding;
  const _ProfileCard({
    required this.title,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.titlePadding = const EdgeInsets.only(bottom: 10),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        border: Border.all(color: const Color(0xCCE6D9CA)),
        boxShadow: AppTheme.raisedShadow,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: titlePadding,
          child: Text(title, style: AppTheme.serif(15.5, color: AppTheme.ink)),
        ),
        child,
      ]),
    );
  }
}

/// Icon tile, label and value, with an "Edit" text button. A missing value shows [placeholder].
class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? value;
  final String? placeholder;
  final VoidCallback? onEdit;

  /// False for rows the user can never change (staff); then no Edit is drawn at all.
  final bool showEdit;
  final bool first;
  final bool last;

  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.onEdit,
    this.showEdit = true,
    this.placeholder,
    this.first = false,
    this.last = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.only(top: first ? 4 : 12, bottom: last ? 4 : 12),
      decoration: last ? null : const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xA6E6D9CA)))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        QeIconTile(icon: icon, size: 36, iconSize: 17),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: AppTheme.sans(10.5, weight: FontWeight.w600, color: AppTheme.muted)),
            const SizedBox(height: 2),
            Text(
              value ?? placeholder ?? '',
              style: value == null
                  ? AppTheme.sans(13, weight: FontWeight.w500, color: AppTheme.muted)
                  : AppTheme.sans(13, weight: FontWeight.w700, color: AppTheme.ink),
            ),
          ]),
        ),
        if (showEdit) ...[
          const SizedBox(width: 10),
          Semantics(
            button: true,
            label: 'Edit $label',
            excludeSemantics: true,
            child: Opacity(
              opacity: onEdit == null ? 0.5 : 1,
              child: QePressable(
                scale: 0.92,
                onTap: onEdit,
                child: Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(12)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(LucideIcons.pencil, size: 12, color: AppTheme.brown),
                    const SizedBox(width: 4),
                    Text('Edit', style: AppTheme.sans(11.5, weight: FontWeight.w700, color: AppTheme.brown)),
                  ]),
                ),
              ),
            ),
          ),
        ],
      ]),
    );
  }
}

/// Account list row: icon tile, label, optional count badge and an arrow (external-link for web pages).
class _AccountRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final int badge;
  final bool external;

  const _AccountRow({required this.icon, required this.label, required this.onTap, this.badge = 0, this.external = false});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: badge > 0 ? '$label, $badge unread' : label,
      excludeSemantics: true,
      child: QePressable(
        scale: 0.985,
        onTap: onTap,
        child: Container(
          height: 46,
          margin: const EdgeInsets.only(bottom: 2),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(children: [
            QeIconTile(icon: icon),
            const SizedBox(width: 10),
            Expanded(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.sans(13.5, weight: FontWeight.w600, color: AppTheme.ink)),
            ),
            if (badge > 0) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: AppTheme.amber, borderRadius: BorderRadius.circular(999)),
                child: Text(badge > 99 ? '99+' : '$badge',
                    style: AppTheme.mono(10.5, weight: FontWeight.w800, color: AppTheme.ink)),
              ),
              const SizedBox(width: 10),
            ],
            Icon(external ? LucideIcons.externalLink : LucideIcons.arrowRight, size: 16, color: AppTheme.muted),
          ]),
        ),
      ),
    );
  }
}

// ── Logo options sheet ─────────────────────────────────────────────────────────

class _LogoOptionsSheet extends StatelessWidget {
  final Future<void> Function() onGallery;
  final Future<void> Function() onCamera;
  final Future<void> Function()? onRemove;

  const _LogoOptionsSheet({required this.onGallery, required this.onCamera, this.onRemove});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: AppTheme.border, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text('Cafe Logo', style: AppTheme.serif(17, color: AppTheme.ink)),
            ),
            const SizedBox(height: 8),
            _option(LucideIcons.images, 'Choose from Gallery', onGallery),
            _option(LucideIcons.camera, 'Take Photo', onCamera),
            if (onRemove != null) _option(LucideIcons.trash2, 'Remove Logo', onRemove!, destructive: true),
          ],
        ),
      ),
    );
  }

  Widget _option(IconData icon, String label, VoidCallback onTap, {bool destructive = false}) {
    return QePressable(
      scale: 0.985,
      onTap: onTap,
      child: Container(
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(children: [
          QeIconTile(
            icon: icon,
            size: 36,
            iconSize: 17,
            bg: destructive ? AppTheme.redBg : AppTheme.sand,
            fg: destructive ? AppTheme.red : AppTheme.brown,
          ),
          const SizedBox(width: 12),
          Text(label,
              style: AppTheme.sans(14, weight: FontWeight.w600, color: destructive ? AppTheme.red : AppTheme.ink)),
        ]),
      ),
    );
  }
}

// ── Edit dialog ────────────────────────────────────────────────────────────────

/// What one "Edit" dialog edits and how it checks and saves the value.
class _EditField {
  final String label;
  final String initialValue;
  final Future<void> Function(String) onSave;
  final TextInputType? keyboardType;
  final int? maxLength;
  final int maxLines;
  final String? hintText;
  final List<TextInputFormatter>? inputFormatters;
  final String? prefix;

  /// Checked before saving; its message shows under the field and nothing is sent.
  final String? Function(String value)? validator;

  const _EditField({
    required this.label,
    required this.initialValue,
    required this.onSave,
    this.keyboardType,
    this.maxLength,
    this.maxLines = 1,
    this.hintText,
    this.inputFormatters,
    this.prefix,
    this.validator,
  });
}

class _EditFieldDialog extends StatefulWidget {
  final _EditField field;
  const _EditFieldDialog({required this.field});

  @override
  State<_EditFieldDialog> createState() => _EditFieldDialogState();
}

class _EditFieldDialogState extends State<_EditFieldDialog> {
  late final TextEditingController _ctrl = TextEditingController(text: widget.field.initialValue);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final value = _ctrl.text.trim();
    if (value == widget.field.initialValue) {
      Navigator.pop(context);
      return;
    }
    final error = widget.field.validator?.call(value);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      await widget.field.onSave(value);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      // The caller already showed a toast; keep the dialog open.
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final field = widget.field;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        QeModalHeader(title: 'Edit ${field.label}'),
        QeLabeledField(
          label: field.label,
          child: TextField(
            controller: _ctrl,
            autofocus: true,
            keyboardType: field.keyboardType,
            inputFormatters: field.inputFormatters,
            maxLength: field.maxLength,
            maxLines: field.maxLines,
            minLines: 1,
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            style: QeInput.text,
            decoration: QeInput.decoration(hint: field.hintText, prefix: field.prefix, errorText: _error),
          ),
        ),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(
            child: QeButton(
              label: 'Cancel',
              variant: QeVariant.secondary,
              size: QeSize.md,
              fullWidth: true,
              onPressed: _saving ? null : () => Navigator.pop(context),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: QeButton(
              label: 'Save',
              size: QeSize.md,
              fullWidth: true,
              loading: _saving,
              onPressed: _save,
            ),
          ),
        ]),
      ],
    );
  }
}

// ── Error state ────────────────────────────────────────────────────────────────

class _ProfileError extends StatelessWidget {
  final VoidCallback onRetry;
  const _ProfileError({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: QeEmptyCard(
            icon: LucideIcons.wifiOff,
            title: 'Could not load your profile',
            message: 'Check your connection and try again.',
            actions: [
              QeButton(
                label: 'Try again',
                variant: QeVariant.secondary,
                size: QeSize.sm,
                icon: LucideIcons.rotateCw,
                onPressed: onRetry,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks for the code sent to the owner's mobile before the account is deleted for good.
class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog();

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _codeController = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  void _confirm() {
    if (_codeController.text.length != 6) {
      setState(() => _error = 'Enter the 6-digit code.');
      return;
    }
    Navigator.of(context).pop(_codeController.text);
  }

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      const QeIconTile(icon: LucideIcons.trash2, size: 44, iconSize: 20, radius: 16, bg: AppTheme.redBg, fg: AppTheme.red),
      const SizedBox(height: 14),
      Text('Delete Cafe Account?', style: AppTheme.serif(18, color: AppTheme.ink, height: 1.375)),
      const SizedBox(height: 6),
      Text(
        'This permanently deletes your cafe account, queue history and customer data. This cannot be undone.',
        style: AppTheme.sans(13, color: AppTheme.body).copyWith(height: 1.6),
      ),
      const SizedBox(height: 14),
      QeLabeledField(
        label: 'Code sent to your WhatsApp',
        child: TextField(
          controller: _codeController,
          autofocus: true,
          keyboardType: TextInputType.number,
          autofillHints: const [AutofillHints.oneTimeCode],
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
          style: AppTheme.mono(16, weight: FontWeight.w800, color: AppTheme.ink),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          decoration: QeInput.decoration(hint: '6-digit code', icon: LucideIcons.messageCircle, errorText: _error),
        ),
      ),
      const SizedBox(height: 8),
      Text('The queue must be closed before deletion.', style: AppTheme.sans(11.5, color: AppTheme.muted)),
      const SizedBox(height: 20),
      Row(children: [
        Expanded(
          child: QeButton(
            label: 'Cancel',
            variant: QeVariant.secondary,
            size: QeSize.md,
            fullWidth: true,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: QeButton(label: 'Delete', variant: QeVariant.destructive, size: QeSize.md, fullWidth: true, onPressed: _confirm),
        ),
      ]),
    ]);
  }
}
