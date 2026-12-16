import 'tek_kid_database.dart';

TekKidDatabase createPlatformTekKidDatabase({
  String dbName = 'tekkid_sdk.db',
}) =>
    InMemoryTekKidDatabase();
