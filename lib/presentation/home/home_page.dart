import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../providers/calibration_provider.dart';
import '../providers/permission_provider.dart';
import '../widgets/status_card.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final permissions = context.watch<PermissionProvider>();
    final calibration = context.watch<CalibrationProvider>();
    final scheme = Theme.of(context).colorScheme;
    final ready = permissions.ready && calibration.ready;

    return Scaffold(
      appBar: AppBar(
        title: const Text('NewVision'),
        actions: [
          IconButton(
            tooltip: 'الإعدادات',
            onPressed: () => context.push('/settings'),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: 0,
        onDestinationSelected: (index) {
          switch (index) {
            case 0: context.go('/'); break;
            case 1: context.push('/calibration'); break;
            case 2: context.push('/tracking'); break;
            case 3: context.push('/settings'); break;
          }
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'الرئيسية'),
          NavigationDestination(icon: Icon(Icons.center_focus_strong_outlined), selectedIcon: Icon(Icons.center_focus_strong), label: 'المعايرة'),
          NavigationDestination(icon: Icon(Icons.visibility_outlined), selectedIcon: Icon(Icons.visibility), label: 'التتبع'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: 'الإعدادات'),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            await permissions.refresh();
            await calibration.refresh();
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
            children: [
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(26),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.visibility_rounded, size: 34, color: scheme.onPrimary),
                    const SizedBox(height: 18),
                    Text(
                      ready ? 'جاهز للتحكم بالنظر' : 'أكمل إعداد NewVision',
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w900,
                        color: scheme.onPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      ready
                          ? 'المعايرة والصلاحيات جاهزة. يمكنك بدء التتبع.'
                          : 'نجهّز الكاميرا والصلاحيات والمعايرة لتجربة مستقرة.',
                      style: TextStyle(color: scheme.onPrimary.withOpacity(.9), height: 1.4),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              StatusCard(
                ready: ready,
                title: ready ? 'النظام جاهز' : 'الإعداد غير مكتمل',
                subtitle: ready ? 'كل المتطلبات الأساسية متوفرة.' : 'تحقق من الصلاحيات ثم أكمل المعايرة.',
              ),
              const SizedBox(height: 8),
              _ActionCard(
                icon: Icons.shield_outlined,
                title: 'الصلاحيات',
                subtitle: 'الكاميرا والعرض فوق التطبيقات وإمكانية الوصول',
                onTap: () => context.push('/permissions'),
              ),
              _ActionCard(
                icon: Icons.center_focus_strong_rounded,
                title: 'المعايرة',
                subtitle: calibration.ready ? 'المعايرة محفوظة' : 'اضبط نقاط النظر التسع',
                onTap: () => context.push('/calibration'),
              ),
              _ActionCard(
                icon: Icons.visibility_outlined,
                title: 'تتبع النظر',
                subtitle: 'الإحداثيات والثقة وحالة الرمش',
                onTap: ready ? () => context.push('/tracking') : () => context.push('/permissions'),
              ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => context.push('/about'),
                    icon: const Icon(Icons.info_outline_rounded),
                    label: const Text('حول التطبيق'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: ready ? () => context.push('/tracking') : () => context.push('/permissions'),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: Text(ready ? 'بدء التتبع' : 'إكمال الإعداد'),
                  ),
                ),
              ]),
              const SizedBox(height: 18),
              Text(
                'المعالجة تتم محلياً على الجهاز ولا يتم حفظ إطارات الكاميرا.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            Container(
              width: 50, height: 50,
              decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: BorderRadius.circular(16)),
              child: Icon(icon, color: scheme.onPrimaryContainer),
            ),
            const SizedBox(width: 14),
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(subtitle, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13, height: 1.3)),
              ],
            )),
            const Icon(Icons.chevron_left_rounded),
          ]),
        ),
      ),
    );
  }
}