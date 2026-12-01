import os
import zipfile

PROJECT_DIR = r"c:\FlutterProjects\wbsb_fixed"
OUTPUT_ZIP = os.path.join(PROJECT_DIR, "West_Bengal_Smart_Bus_Startup.zip")

EXCLUDE_DIRS = {
    ".dart_tool",
    "build",
    ".idea",
    ".vscode",
    "scratch",
    "ephemeral",
    ".git",
    ".gradle",
    "gradle"
}

EXCLUDE_FILES = {
    "West_Bengal_Smart_Bus_Startup.zip"
}

print(f"Creating ZIP archive at {OUTPUT_ZIP}...")

with zipfile.ZipFile(OUTPUT_ZIP, 'w', zipfile.ZIP_DEFLATED) as zipf:
    for root, dirs, files in os.walk(PROJECT_DIR):
        # Filter directories in place
        dirs[:] = [d for d in dirs if d not in EXCLUDE_DIRS and not d.startswith('.git')]
        
        for file in files:
            if file in EXCLUDE_FILES or file.endswith('.zip') or file.endswith('.pyc'):
                continue
            
            full_path = os.path.join(root, file)
            rel_path = os.path.relpath(full_path, PROJECT_DIR)
            
            try:
                zipf.write(full_path, rel_path)
            except PermissionError:
                pass

zip_size_mb = os.path.getsize(OUTPUT_ZIP) / (1024 * 1024)
print(f"SUCCESS: ZIP created successfully ({zip_size_mb:.2f} MB)")
