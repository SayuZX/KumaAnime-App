#!/usr/bin/env python3
"""Stage Nova World data for the signed resource release pipeline."""
import subprocess
from pathlib import Path


if __name__ == '__main__':
    root = Path(__file__).resolve().parents[2]
    subprocess.run(['npm', 'run', 'resources'], cwd=root / 'game_engine', check=True)
    print(root / 'build' / 'nova-resources' / 'catalog.json')
