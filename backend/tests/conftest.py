import os
import tempfile

import pytest

_db = tempfile.NamedTemporaryFile(suffix=".db", delete=False)
os.environ["MOONTIME_DATABASE_URL"] = f"sqlite:///{_db.name}"

from fastapi.testclient import TestClient  # noqa: E402

from app.database import Base, engine  # noqa: E402
from app.main import app  # noqa: E402


@pytest.fixture()
def client():
    Base.metadata.drop_all(bind=engine)
    Base.metadata.create_all(bind=engine)
    with TestClient(app) as c:
        yield c


@pytest.fixture()
def auth(client):
    r = client.post("/auth/register", json={"email": "a@b.com", "password": "password123", "name": "Aisyah"})
    assert r.status_code == 201
    return {"Authorization": f"Bearer {r.json()['access_token']}"}
