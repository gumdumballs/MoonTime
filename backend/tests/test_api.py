from datetime import date, timedelta

T = date.today()


def d(days_ago: int) -> str:
    return (T - timedelta(days=days_ago)).isoformat()


def test_register_login_and_duplicate(client):
    body = {"email": "x@y.com", "password": "password123", "name": "Nadia"}
    assert client.post("/auth/register", json=body).status_code == 201
    assert client.post("/auth/register", json=body).status_code == 409
    assert client.post("/auth/login", json={"email": "x@y.com", "password": "wrong-pass"}).status_code == 401
    assert client.post("/auth/login", json={"email": "X@Y.com", "password": "password123"}).status_code == 200


def test_requires_auth(client):
    assert client.get("/dashboard").status_code == 401


def test_profile_setup_creates_first_cycle(client, auth):
    r = client.put("/me/profile", headers=auth, json={"age": 22, "avg_cycle_length": 30, "last_period_start": d(10)})
    assert r.status_code == 200 and r.json()["profile_completed"]
    cycles = client.get("/cycles", headers=auth).json()
    assert len(cycles) == 1 and cycles[0]["end_date"]
    dash = client.get("/dashboard", headers=auth).json()
    assert dash["cycle_day"] == 11
    assert dash["prediction"]["prediction_start_date"] == d(10 - 30)
    assert dash["prediction"]["method"] == "baseline"


def test_validation(client, auth):
    future = (T + timedelta(days=2)).isoformat()
    assert client.post("/cycles", headers=auth, json={"start_date": future}).status_code == 422
    assert client.post("/cycles", headers=auth, json={"start_date": d(5), "end_date": d(8)}).status_code == 422
    assert client.put(f"/logs/{future}", headers=auth, json={"mood": "happy"}).status_code == 422
    assert client.put(f"/logs/{d(1)}", headers=auth, json={}).status_code == 422
    assert client.put(f"/logs/{d(1)}", headers=auth, json={"pain_intensity": 11}).status_code == 422
    assert client.put(f"/logs/{d(1)}", headers=auth, json={"symptoms": [{"name": "dragon pox"}]}).status_code == 422


def test_full_flow_predictions_insights_reports(client, auth):
    for ago, end in [(120, 115), (90, 86), (61, 56), (30, 25)]:
        r = client.post("/cycles", headers=auth, json={"start_date": d(ago), "end_date": d(end)})
        assert r.status_code == 201, r.text
    for ago in (30, 29, 28):
        r = client.put(f"/logs/{d(ago)}", headers=auth, json={
            "flow_intensity": "heavy", "pain_intensity": 8, "mood": "irritated", "notes": "rough day",
            "symptoms": [{"name": "cramps", "severity": 3}, {"name": "Back aches".replace(" a", "a")}],
        })
        assert r.status_code == 200, r.text
        assert r.json()["cycle_id"] is not None
    # replaying the same log (offline retry) must not duplicate
    client.put(f"/logs/{d(28)}", headers=auth, json={"mood": "sad", "symptoms": [{"name": "cramps"}]})
    logs = client.get("/logs", headers=auth).json()
    assert len(logs) == 3 and len(logs[-1]["symptoms"]) == 1

    cycles = client.get("/cycles", headers=auth).json()
    assert [c["cycle_length_days"] for c in cycles] == [30, 29, 31, None]
    assert cycles[-1]["flow_intensity"] == "heavy"

    preds = client.get("/predictions", headers=auth).json()
    assert len(preds) == 3
    assert 0 < preds[0]["confidence_score"] <= 1

    ins = client.get("/insights", headers=auth).json()
    assert ins["cycle_stats"]["cycles_tracked"] == 3
    assert ins["top_symptoms"][0]["name"] == "cramps"
    assert ins["avg_pain_by_phase"]["menstrual"] == 8.0

    r = client.post("/reports", headers=auth, json={"format": "csv", "last_n_cycles": 3})
    assert r.status_code == 200 and r.headers["content-type"].startswith("text/csv")
    text = r.content.decode("utf-8-sig")
    assert "CYCLES" in text and "DAILY LOGS" in text and "cramps (3)" in text

    r = client.post("/reports", headers=auth, json={"format": "pdf", "date_range_start": d(100)})
    assert r.status_code == 200 and r.content[:4] == b"%PDF"
    assert len(client.get("/reports", headers=auth).json()) == 2


def test_overlapping_period_rejected(client, auth):
    client.post("/cycles", headers=auth, json={"start_date": d(10), "end_date": d(5)})
    assert client.post("/cycles", headers=auth, json={"start_date": d(8)}).status_code == 422


def test_sync_batch(client, auth):
    r = client.post("/sync", headers=auth, json={
        "cycles": [{"start_date": d(40)}, {"start_date": d(12)}],
        "logs": [{"log_date": d(12), "flow_intensity": "medium"},
                 {"log_date": (T + timedelta(days=3)).isoformat(), "mood": "happy"}],
    })
    res = r.json()
    assert all(c["ok"] for c in res["cycles"])
    assert res["logs"][0]["ok"] and not res["logs"][1]["ok"]
    cycles = client.get("/cycles", headers=auth).json()
    assert cycles[0]["end_date"] is not None  # open period auto-closed when the next one started


def test_community(client, auth):
    p = client.post("/community/posts", headers=auth, json={"title": "Hi", "body": "First post", "anonymous": True}).json()
    assert p["author"] == "Anonymous" and p["mine"]
    client.post(f"/community/posts/{p['post_id']}/like", headers=auth)
    assert client.get("/community/posts?sort=popular", headers=auth).json()[0]["likes"] == 1


def test_delete_account(client, auth):
    assert client.delete("/me", headers=auth).status_code == 204
    assert client.get("/me", headers=auth).status_code == 401
