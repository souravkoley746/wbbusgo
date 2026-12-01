import zipfile

zip_path = r"c:\FlutterProjects\wbsb_fixed\West_Bengal_Smart_Bus_Startup.zip"

with zipfile.ZipFile(zip_path, 'r') as z:
    file_list = z.namelist()

print(f"Total files in ZIP: {len(file_list)}")

required_checks = [
    "pubspec.yaml",
    "README.md",
    "firebase.json",
    "lib/main.dart",
    "lib/data/datasources/bus_local_datasource.dart",
    "assets/data/buses.json",
    "assets/data/routes.json",
    "assets/data/stops.json",
    "assets/data/timetable.json",
    "assets/data/operators.json",
    "assets/data/agencies.json",
    "android/build.gradle.kts",
    "ios/Runner.xcodeproj/project.pbxproj",
    "web/index.html",
    "test/resolve_live_location_usecase_test.dart",
    "test/widget_test.dart",
    "DEPLOYMENT.md",
    "firebase/firestore.rules",
    "lib/domain/usecases/predict_bus_location_usecase.dart",
    "lib/presentation/screens/web/web_landing_screen.dart",
    "lib/presentation/screens/web/admin_dashboard_screen.dart"
]

all_passed = True
for check in required_checks:
    found = any(f == check or f.replace('\\', '/') == check for f in file_list)
    if found:
        print(f"  [OK] {check}")
    else:
        print(f"  [MISSING] {check}")
        all_passed = False

if all_passed:
    print("\nZIP ARCHIVE VERIFICATION PASSED PERFECTLY!")
else:
    print("\nZIP ARCHIVE VERIFICATION FAILED!")
