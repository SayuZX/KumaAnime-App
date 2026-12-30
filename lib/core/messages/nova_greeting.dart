/// Bundled artwork is addressed by a closed wire vocabulary, never a path or
/// a URL taken from a message. Keep these IDs stable across app upgrades.
enum NovaGreeting {
  waving('nova:greeting/waving'),
  hello('nova:greeting/hello'),
  happy('nova:greeting/happy'),
  peek('nova:greeting/peek'),
  heart('nova:greeting/heart');

  const NovaGreeting(this.reference);

  final String reference;

  static NovaGreeting? fromReference(String reference) {
    for (final greeting in values) {
      if (reference == greeting.reference) return greeting;
    }
    return null;
  }
}
