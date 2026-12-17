"""
一次跑完所有範本：python run_all.py
（data/ 沒有示範數據時會先產生。）
"""
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
if not any((ROOT / "data").glob("*.csv")):
    subprocess.run([sys.executable, str(ROOT / "make_example_data.py")], check=True)

failed = []
for t in sorted((ROOT / "templates").glob("[0-9][0-9]_*.py")):
    print(f"── {t.name}")
    r = subprocess.run([sys.executable, str(t)], cwd=ROOT)
    if r.returncode:
        failed.append(t.name)

print("\n全部完成，圖在 output/。" if not failed else f"\n這些範本出錯：{', '.join(failed)}")
sys.exit(1 if failed else 0)
