import os
import sys
import unittest

sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), "..")))

from app import app  # noqa: E402


class AppTests(unittest.TestCase):
    def setUp(self):
        self.client = app.test_client()

    def test_index_says_hello_world(self):
        resp = self.client.get("/")
        self.assertEqual(resp.status_code, 200)
        self.assertIn(b"Hello, World!", resp.data)

    def test_healthz(self):
        resp = self.client.get("/healthz")
        self.assertEqual(resp.status_code, 200)
        self.assertEqual(resp.get_json()["status"], "ok")

        def test_work_is_capped(self):
            resp = self.client.get("/work?ms=5000")
            self.assertEqual(resp.status_code, 200)
            self.assertEqual(resp.get_json()["worked_ms"], 200)


if __name__ == "__main__":
    unittest.main()
