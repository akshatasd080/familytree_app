/// Facebook / Instagram / LinkedIn profile links (matches web `FamilyProfile.jsx`
/// `SOCIAL_FIELDS` + `normalizeSocialUrl`, and backend `normalizeSocialUrl`).
class SocialField {
  const SocialField({
    required this.key,
    required this.label,
    required this.placeholder,
  });

  final String key;
  final String label;
  final String placeholder;
}

const kSocialFields = <SocialField>[
  SocialField(
    key: 'facebook',
    label: 'Facebook',
    placeholder: 'https://facebook.com/your.profile',
  ),
  SocialField(
    key: 'instagram',
    label: 'Instagram',
    placeholder: 'https://instagram.com/your.profile',
  ),
  SocialField(
    key: 'linkedin',
    label: 'LinkedIn',
    placeholder: 'https://linkedin.com/in/your-profile',
  ),
];

/// Blank stays blank. A pasted link without http(s) gets https://.
/// Invalid text returns null.
String? normalizeSocialUrl(String? raw) {
  final value = (raw ?? '').trim();
  if (value.isEmpty) return '';
  final withProtocol =
      RegExp(r'^https?://', caseSensitive: false).hasMatch(value)
          ? value
          : 'https://$value';
  final uri = Uri.tryParse(withProtocol);
  if (uri == null) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  if (uri.host.isEmpty || !uri.host.contains('.')) return null;
  return uri.toString();
}

/// Tree-card line options (matches web `TREE_CARD_OPTIONS`).
const kTreeCardOptions = <(String, String)>[
  ('education', 'Education'),
  ('job', 'Job title'),
  ('occupation', 'Occupation'),
];
