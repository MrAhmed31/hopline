/// A single location shared as a geo URI in an encrypted text message.
class SharedLocation {
  const SharedLocation._(this.latitude, this.longitude);

  final double latitude;
  final double longitude;

  static SharedLocation? fromCoordinates(double latitude, double longitude) {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude.abs() > 90 ||
        longitude.abs() > 180) {
      return null;
    }
    return SharedLocation._(latitude, longitude);
  }

  static SharedLocation? fromMessage(String text) {
    if (!text.startsWith('geo:')) {
      return null;
    }
    final coordinates = text.substring(4).split(',');
    if (coordinates.length != 2) {
      return null;
    }
    final latitude = double.tryParse(coordinates[0]);
    final longitude = double.tryParse(coordinates[1]);
    if (latitude == null || longitude == null) {
      return null;
    }
    return fromCoordinates(latitude, longitude);
  }

  String get coordinates =>
      '${latitude.toStringAsFixed(6)},${longitude.toStringAsFixed(6)}';

  String get message => 'geo:$coordinates';
}
