import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../services/network_firewall_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/glass_widgets.dart';

/// Outbound HTTPS & Network Firewall Control Panel for JARVIS.
class FirewallSettingsScreen extends StatefulWidget {
  const FirewallSettingsScreen({super.key});

  @override
  State<FirewallSettingsScreen> createState() => _FirewallSettingsScreenState();
}

class _FirewallSettingsScreenState extends State<FirewallSettingsScreen> {
  final _fw = NetworkFirewallService.instance;
  final _allowController = TextEditingController();
  final _blockController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _fw.addListener(_onFirewallChanged);
  }

  @override
  void dispose() {
    _fw.removeListener(_onFirewallChanged);
    _allowController.dispose();
    _blockController.dispose();
    super.dispose();
  }

  void _onFirewallChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _addDomain({required bool block}) async {
    final controller = block ? _blockController : _allowController;
    final raw = controller.text.trim();
    if (raw.isEmpty) return;

    final added = block
        ? await _fw.addBlockedDomain(raw)
        : await _fw.addAllowedDomain(raw);

    if (!mounted) return;
    if (added) {
      controller.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            block
                ? 'Blocked ${NetworkFirewallService.normalizeDomain(raw)}'
                : 'Allowlisted ${NetworkFirewallService.normalizeDomain(raw)}',
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid new domain or host.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final statusColor = !_fw.enabled
        ? AppTheme.warning
        : (_fw.mode == FirewallMode.strictAllowlist
            ? AppTheme.success
            : AppTheme.arcCyan);
    final statusLabel = !_fw.enabled
        ? 'HTTPS ONLY (ALLOWLIST OFF)'
        : (_fw.mode == FirewallMode.strictAllowlist
            ? 'STRICT FIREWALL ACTIVE'
            : 'MONITOR MODE ACTIVE');

    return LiquidGlassScaffold(
      isJarvis: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text('HTTPS & Firewall'),
        actions: [
          IconButton(
            tooltip: 'Reset counters',
            onPressed: _fw.resetStats,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
          children: [
            _statusCard(theme, statusColor, statusLabel),
            const SizedBox(height: 16),
            _policiesCard(theme),
            const SizedBox(height: 16),
            _domainListCard(
              theme: theme,
              title: 'Custom Allowlist',
              subtitle: 'Additional HTTPS hosts permitted in strict mode.',
              icon: Icons.verified_user_outlined,
              accent: AppTheme.arcCyan,
              domains: _fw.customAllowlist,
              controller: _allowController,
              hint: 'e.g. api.example.com',
              onAdd: () => _addDomain(block: false),
              onRemove: _fw.removeAllowedDomain,
            ),
            const SizedBox(height: 16),
            _domainListCard(
              theme: theme,
              title: 'Custom Blocklist',
              subtitle: 'Always denied across every mode (including redirects).',
              icon: Icons.block_rounded,
              accent: AppTheme.danger,
              domains: _fw.customBlocklist,
              controller: _blockController,
              hint: 'e.g. tracker.example.com',
              onAdd: () => _addDomain(block: true),
              onRemove: _fw.removeBlockedDomain,
            ),
            const SizedBox(height: 16),
            _trustedDefaultsCard(theme),
            const SizedBox(height: 16),
            _auditLogCard(theme),
          ],
        ),
      ),
    );
  }

  Widget _statusCard(ThemeData theme, Color color, String label) {
    return GlassCard(
      borderRadius: 22,
      borderColor: color.withValues(alpha: 0.45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(Icons.security_rounded, color: color, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: color,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Strict TLS + Android Network Security Config active',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _statTile('Allowed', '${_fw.allowedCount}', AppTheme.success),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _statTile('Blocked', '${_fw.blockedCount}', AppTheme.danger),
              ),
            ],
          ),
          if (_fw.lastBlockedReason != null) ...[
            const SizedBox(height: 12),
            Text(
              'Last block: ${_fw.lastBlockedReason}',
              style: theme.textTheme.bodySmall?.copyWith(color: AppTheme.danger),
            ),
          ],
          const SizedBox(height: 10),
          Text(
            'Scope: protects JARVIS outbound network requests (HTTP/HTTPS/WS/WSS) and enforces OS cleartext restrictions for this app. It does not intercept unrelated third-party apps.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontSize: 11,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  Widget _statTile(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: color.withValues(alpha: 0.85),
            ),
          ),
        ],
      ),
    );
  }

  Widget _policiesCard(ThemeData theme) {
    return GlassCard(
      borderRadius: 22,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Security Policies',
            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Enable Firewall Filtering'),
            subtitle: const Text(
              'Enforce allowlist, port limits, and rate limiting. HTTPS & blocklist remain enforced even when off.',
              style: TextStyle(fontSize: 12),
            ),
            value: _fw.enabled,
            onChanged: _fw.setEnabled,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Strict Allowlist Mode'),
            subtitle: Text(
              _fw.mode == FirewallMode.strictAllowlist
                  ? 'Blocks unknown external hosts & bare IP literals.'
                  : 'Monitor mode: logs unknown HTTPS hosts without blocking.',
              style: const TextStyle(fontSize: 12),
            ),
            value: _fw.mode == FirewallMode.strictAllowlist,
            onChanged: (v) => _fw.setMode(
              v ? FirewallMode.strictAllowlist : FirewallMode.monitorOnly,
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Allow Loopback HTTP (Ollama)'),
            subtitle: const Text(
              'Permits http://127.0.0.1 and http://localhost for local on-device AI.',
              style: TextStyle(fontSize: 12),
            ),
            value: _fw.allowLoopbackHttp,
            onChanged: _fw.setAllowLoopbackHttp,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Allow Private LAN HTTP'),
            subtitle: const Text(
              'Only for local Home Assistant if HTTPS isn\'t configured. Android Network Security Config still blocks non-loopback HTTP unless TLS is enabled.',
              style: TextStyle(fontSize: 12),
            ),
            value: _fw.allowLanHttp,
            onChanged: _fw.setAllowLanHttp,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Rate Limiting (${_fw.maxRequestsPerMinute} req/min per host)'),
            subtitle: const Text(
              'Blocks runaway loops and burst flooding per destination host.',
              style: TextStyle(fontSize: 12),
            ),
            value: _fw.rateLimitEnabled,
            onChanged: _fw.setRateLimitEnabled,
          ),
        ],
      ),
    );
  }

  Widget _domainListCard({
    required ThemeData theme,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color accent,
    required List<String> domains,
    required TextEditingController controller,
    required String hint,
    required VoidCallback onAdd,
    required Future<void> Function(String) onRemove,
  }) {
    return GlassCard(
      borderRadius: 22,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: accent, size: 18),
              const SizedBox(width: 8),
              Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  decoration: InputDecoration(
                    hintText: hint,
                    isDense: true,
                  ),
                  onSubmitted: (_) => onAdd(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: onAdd,
                child: const Text('Add'),
              ),
            ],
          ),
          if (domains.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: domains
                  .map(
                    (domain) => InputChip(
                      label: Text(domain, style: const TextStyle(fontSize: 12)),
                      onDeleted: () => onRemove(domain),
                    ),
                  )
                  .toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _trustedDefaultsCard(ThemeData theme) {
    return GlassCard(
      borderRadius: 22,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Built-In Trusted HTTPS Hosts (${NetworkFirewallService.defaultTrustedDomains.length})',
            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'Your configured AI endpoint and Home Assistant host are also trusted dynamically when valid.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: NetworkFirewallService.defaultTrustedDomains
                .map(
                  (d) => GlassPill(
                    label: d,
                    color: AppTheme.arcCyanDim,
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _auditLogCard(ThemeData theme) {
    final fmt = DateFormat.Hms();
    return GlassCard(
      borderRadius: 22,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Recent Traffic Log (${_fw.events.length})',
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              TextButton(
                onPressed: _fw.events.isEmpty ? null : _fw.clearEvents,
                child: const Text('Clear'),
              ),
            ],
          ),
          if (_fw.events.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'No outbound connections recorded yet.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _fw.events.length > 25 ? 25 : _fw.events.length,
              separatorBuilder: (_, _) => const Divider(height: 12),
              itemBuilder: (_, i) {
                final ev = _fw.events[i];
                final badgeColor = ev.allowed ? AppTheme.success : AppTheme.danger;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: badgeColor.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        ev.allowed ? 'ALLOW' : 'BLOCK',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: badgeColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${ev.method} ${ev.scheme}://${ev.host}:${ev.port}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            '${fmt.format(ev.timestamp)} • ${ev.reason}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}
