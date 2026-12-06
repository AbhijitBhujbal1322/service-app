import 'package:flutter/material.dart';

import '../../services/api_service.dart';

// Staff with roles, zones and areas (SRV-04, SRV-06 to SRV-10, SRV-19).
// Adding / editing needs Admin or Service Head; others can only view.
class StaffScreen extends StatefulWidget {
  const StaffScreen({super.key});

  @override
  State<StaffScreen> createState() => _StaffScreenState();
}

class _StaffScreenState extends State<StaffScreen> {
  static const Color navy = Color(0xFF172B4D);
  static const Color teal = Color(0xFF16B8A6);

  static const List<String> _roles = [
    'Admin',
    'Service Head',
    'Zone Head',
    'Area Supervisor',
    'Technician',
    'Service Partner',
  ];

  List<Map<String, dynamic>> _users = [];
  List<Map<String, dynamic>> _zones = [];
  bool _loading = true;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _message(String text, {Color color = Colors.orange}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), backgroundColor: color, behavior: SnackBarBehavior.floating),
    );
  }

  List<Map<String, dynamic>> _list(dynamic value) => value is List
      ? value.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
      : [];

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = '';
    });
    try {
      final users = await ApiService.get('users');
      final zones = await ApiService.get('zones');
      if (!mounted) return;
      setState(() {
        _users = _list(users['data']?['users']);
        _zones = _list(zones['data']?['zones']);
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Map<String, dynamic>> get _areas => [
    for (final zone in _zones)
      for (final area in _list(zone['areas'])) {...area, 'zone_name': zone['name']},
  ];

  // ---------------- Staff ----------------

  Future<void> _editUser([Map<String, dynamic>? user]) async {
    final name = TextEditingController(text: '${user?['name'] ?? ''}');
    final email = TextEditingController(text: '${user?['email'] ?? ''}');
    final phone = TextEditingController(text: '${user?['phone'] ?? ''}');
    final password = TextEditingController();
    final skills = TextEditingController(text: '${user?['skills'] ?? 'repair,installation'}');
    final maxJobs = TextEditingController(text: '${user?['max_daily_jobs'] ?? 6}');
    final company = TextEditingController(text: '${user?['partner_company'] ?? ''}');
    var role = '${user?['role'] ?? 'Technician'}';
    int? zoneId = (user?['zone_id'] as num?)?.toInt();
    int? areaId = (user?['area_id'] as num?)?.toInt();
    var active = user?['is_active'] != false;

    final save = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final field = role == 'Technician' || role == 'Service Partner';
          return AlertDialog(
            title: Text(user == null ? 'Add staff' : 'Edit ${user['name']}'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(controller: name, decoration: const InputDecoration(labelText: 'Name')),
                  if (user == null)
                    TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email (login)')),
                  TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone')),
                  TextField(
                    controller: password,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: user == null ? 'Password (min 10)' : 'New password (leave empty)',
                    ),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: role,
                    decoration: const InputDecoration(labelText: 'Role'),
                    items: _roles.map((r) => DropdownMenuItem(value: r, child: Text(r))).toList(),
                    onChanged: (value) => setDialogState(() => role = value ?? role),
                  ),
                  if (role == 'Zone Head')
                    DropdownButtonFormField<int>(
                      initialValue: zoneId,
                      decoration: const InputDecoration(labelText: 'Zone'),
                      items: _zones
                          .map((z) => DropdownMenuItem(value: (z['id'] as num).toInt(), child: Text('${z['name']}')))
                          .toList(),
                      onChanged: (value) => setDialogState(() => zoneId = value),
                    ),
                  if (role != 'Zone Head' && role != 'Admin' && role != 'Service Head')
                    DropdownButtonFormField<int?>(
                      initialValue: areaId,
                      decoration: const InputDecoration(labelText: 'Area'),
                      items: [
                        const DropdownMenuItem<int?>(value: null, child: Text('No area')),
                        ..._areas.map((a) => DropdownMenuItem<int?>(
                          value: (a['id'] as num).toInt(),
                          child: Text('${a['zone_name']} / ${a['name']}'),
                        )),
                      ],
                      onChanged: (value) => setDialogState(() => areaId = value),
                    ),
                  if (field) ...[
                    TextField(
                      controller: skills,
                      decoration: const InputDecoration(
                        labelText: 'Skills (comma separated)',
                        helperText: 'e.g. repair, installation, electronics',
                      ),
                    ),
                    TextField(
                      controller: maxJobs,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Max open jobs'),
                    ),
                  ],
                  if (role == 'Service Partner')
                    TextField(controller: company, decoration: const InputDecoration(labelText: 'Partner company')),
                  if (user != null)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Active'),
                      value: active,
                      onChanged: (value) => setDialogState(() => active = value),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
              ElevatedButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Save')),
            ],
          );
        },
      ),
    );

    final field = role == 'Technician' || role == 'Service Partner';
    final body = <String, dynamic>{
      'name': name.text.trim(),
      if (user == null) 'email': email.text.trim(),
      'phone': phone.text.trim(),
      if (password.text.isNotEmpty) 'password': password.text,
      'role': role,
      if (role == 'Zone Head') 'zone_id': zoneId,
      if (role != 'Zone Head' && role != 'Admin' && role != 'Service Head') 'area_id': areaId,
      if (field) 'skills': skills.text.trim(),
      if (field) 'max_daily_jobs': int.tryParse(maxJobs.text.trim()) ?? 6,
      if (role == 'Service Partner') 'partner_company': company.text.trim(),
      if (user != null) 'is_active': active,
    };

    for (final c in [name, email, phone, password, skills, maxJobs, company]) {
      c.dispose();
    }

    if (save != true || !mounted) return;

    try {
      if (user == null) {
        await ApiService.post('users', body: body);
      } else {
        await ApiService.patch('users/${user['id']}', body: body);
      }
      _message('Saved.', color: const Color(0xFF20A46B));
      await _load();
    } catch (e) {
      _message(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  // ---------------- Zones / areas ----------------

  Future<void> _addZone() async {
    final name = await _ask('New zone', 'Zone name', '');
    if (name == null || name.isEmpty || !mounted) return;
    try {
      await ApiService.post('zones', body: {'name': name});
      await _load();
    } catch (e) {
      _message(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _editArea(Map<String, dynamic> zone, [Map<String, dynamic>? area]) async {
    final name = area == null ? await _ask('New area in ${zone['name']}', 'Area name', '') : '${area['name']}';
    if (name == null || name.isEmpty || !mounted) return;

    final pins = await _ask('PIN codes for $name', 'Comma separated 6-digit PIN codes', '${area?['pincodes'] ?? ''}');
    if (pins == null || !mounted) return;

    try {
      if (area == null) {
        await ApiService.post('areas', body: {'zone_id': zone['id'], 'name': name, 'pincodes': pins});
      } else {
        await ApiService.patch('areas/${area['id']}', body: {'pincodes': pins});
      }
      await _load();
    } catch (e) {
      _message(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<String?> _ask(String title, String label, String initial) async {
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(controller: controller, autofocus: true, decoration: InputDecoration(labelText: label)),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.of(dialogContext).pop(controller.text.trim()), child: const Text('OK')),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: navy,
          foregroundColor: Colors.white,
          title: const Text('Staff & Areas'),
          bottom: const TabBar(
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            indicatorColor: teal,
            tabs: [Tab(text: 'Staff'), Tab(text: 'Zones & Areas')],
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error.isNotEmpty
            ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error, textAlign: TextAlign.center)))
            : TabBarView(children: [_staffTab(), _zonesTab()]),
      ),
    );
  }

  Widget _staffTab() {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-staff',
        backgroundColor: teal,
        foregroundColor: Colors.white,
        onPressed: () => _editUser(),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Add Staff'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 90),
          children: _users.map((u) {
            final place = [u['zone_name'], u['area_name']].where((e) => e != null).join(' / ');
            return ListTile(
              onTap: () => _editUser(u),
              leading: CircleAvatar(
                backgroundColor: teal.withValues(alpha: 0.15),
                child: Text('${u['name']}'.isEmpty ? '?' : '${u['name']}'[0].toUpperCase()),
              ),
              title: Text('${u['name']}${u['is_active'] == false ? ' (inactive)' : ''}'),
              subtitle: Text([
                '${u['role']}',
                if (place.isNotEmpty) place,
                if ('${u['skills'] ?? ''}'.isNotEmpty) 'skills: ${u['skills']}',
              ].join(' · ')),
              trailing: const Icon(Icons.edit_outlined),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _zonesTab() {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-zone',
        backgroundColor: teal,
        foregroundColor: Colors.white,
        onPressed: _addZone,
        icon: const Icon(Icons.add_location_alt_outlined),
        label: const Text('Add Zone'),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 90),
        children: _zones.map((zone) {
          final areas = _list(zone['areas']);
          return ExpansionTile(
            initiallyExpanded: true,
            title: Text('${zone['name']}', style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text('${areas.length} area(s)'),
            children: [
              ...areas.map((area) => ListTile(
                onTap: () => _editArea(zone, area),
                title: Text('${area['name']}'),
                subtitle: Text('PIN: ${'${area['pincodes']}'.isEmpty ? '-' : area['pincodes']}'),
                trailing: const Icon(Icons.edit_outlined),
              )),
              TextButton.icon(
                onPressed: () => _editArea(zone),
                icon: const Icon(Icons.add),
                label: const Text('Add area'),
              ),
            ],
          );
        }).toList(),
      ),
    );
  }
}
