from httpx import AsyncClient

from tests.helpers import API


async def test_health_ok(client: AsyncClient) -> None:
    resp = await client.get(f"{API}/health")
    assert resp.status_code == 200
    body = resp.json()
    assert body["status"] == "ok"
    assert body["service"] == "cici-english"
