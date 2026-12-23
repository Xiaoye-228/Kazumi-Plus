/// Fork-specific marker/config for the native Lanerc protocol adapter.
///
/// The protocol itself is implemented in code because it needs signed requests,
/// encrypted JSON envelopes, protobuf play responses and stateful guest
/// credentials. The accompanying rule only declares that this adapter is
/// enabled. An optional [apiHost] pin is useful for debugging or when DoH is
/// unavailable; leave it empty to use automatic node discovery.
class LanercConfig {
  LanercConfig({this.enabled = true, this.apiHost = ''});

  bool enabled;
  String apiHost;

  factory LanercConfig.fromJson(Map<String, dynamic> json) {
    return LanercConfig(
      enabled: json['enabled'] as bool? ?? true,
      apiHost: (json['apiHost'] as String? ?? '').trim(),
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    if (apiHost.trim().isNotEmpty) 'apiHost': apiHost.trim(),
  };
}
