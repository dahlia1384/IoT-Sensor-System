import os

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
DB_PATH  = os.environ.get("DB_PATH",  os.path.join(BASE_DIR, "sensors.db"))
HOST     = os.environ.get("HOST",     "0.0.0.0")
PORT     = int(os.environ.get("PORT", 8080))
