import 'package:postgres/postgres.dart' as pg;

/// [value] in Postgres's input syntax when it is one of the driver's
/// geometric objects (`Point(1.0,2.0)` → `(1.0,2.0)`), else null. Dart's
/// shortest round-trip doubles parse back to the same float8, so the server
/// reads exactly the value it sent.
String? pgGeometryText(Object value) => switch (value) {
  pg.Point() => _point(value),
  pg.Line() => '{${value.a},${value.b},${value.c}}',
  pg.LineSegment() => '[${_point(value.p1)},${_point(value.p2)}]',
  pg.Box() => '${_point(value.p1)},${_point(value.p2)}',
  // Path extends Polygon, so it has to come first.
  pg.Path() => value.open ? '[${_points(value)}]' : '(${_points(value)})',
  pg.Polygon() => '(${_points(value)})',
  pg.Circle() => '<${_point(value.center)},${value.radius}>',
  _ => null,
};

String _point(pg.Point point) => '(${point.latitude},${point.longitude})';

String _points(pg.Polygon polygon) => polygon.points.map(_point).join(',');
