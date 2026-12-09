import os
from fastapi import FastAPI

app = FastAPI(title="Zero-Downtime API")

APP_VERSION = os.getenv("APP_VERSION", "v1.0.0")
APP_SLOT = os.getenv("APP_SLOT", "unknown")


@app.get("/")
def root():
    return {
        "status": "ok",
        "version": APP_VERSION,
        "slot": APP_SLOT,
    }


@app.get("/health")
def health():
    return {"healthy": True, "version": APP_VERSION}
