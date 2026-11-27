// Mirrors the shared Firebase claim-verification compareClaim thresholds and
// word overlap. This is advisory only; a staff member must inspect evidence.
class OwnershipComparison {
  const OwnershipComparison(this.score, this.verdict);
  final double score;
  final String verdict;
}

OwnershipComparison compareOwnership(String? registered, String? answer) {
  Set<String> words(String? value) {
    final folded = (value ?? '')
        .toLowerCase()
        .replaceAll(RegExp('[áàâäã]'), 'a')
        .replaceAll(RegExp('[éèêë]'), 'e')
        .replaceAll(RegExp('[íìîï]'), 'i')
        .replaceAll(RegExp('[óòôöõ]'), 'o')
        .replaceAll(RegExp('[úùûü]'), 'u')
        .replaceAll('ñ', 'n')
        .replaceAll(RegExp(r'[^a-z\s]'), ' ');
    return folded
        .split(RegExp(r'\s+'))
        .where((word) => word.length >= 3)
        .toSet();
  }

  final expected = words(registered);
  final given = words(answer);
  final score = expected.isEmpty
      ? 0.0
      : expected.where(given.contains).length / expected.length;
  final verdict = score >= 0.6
      ? 'LIKELY_MATCH'
      : score >= 0.3
      ? 'PARTIAL_MATCH'
      : 'NO_MATCH';
  return OwnershipComparison(score, verdict);
}
