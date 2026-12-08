#!/usr/bin/env python3
"""
Создаёт 12 тестовых аккаунтов (все 4 роли) в Supabase Auth и заполняет profiles + warehouse_access.
Пароль читается из переменной окружения TEST_USER_PASSWORD или вводится с клавиатуры.
НИКОГДА не коммитьте .env или test_credentials.txt в GitHub!
"""
import os
import json
import getpass
import urllib.request
import urllib.error

WH_1 = "567131a5-4d93-529d-885c-40275e961693"
WH_2 = "8e690c79-a9f8-589f-a95c-210f32e70f42"
WH_3 = "49d70091-1f5a-5a35-a35f-413b27d0377d"

# Wait: compute exact UUID5 matching seed.sql!
import uuid
def det_uuid(ns, val):
    return str(uuid.uuid5(uuid.NAMESPACE_DNS, f"stockcontrol.{ns}.{val}"))

WH_1 = det_uuid("wh", 1)
WH_2 = det_uuid("wh", 2)
WH_3 = det_uuid("wh", 3)

TEST_USERS = [
    ("manager1@stockcontrol.local", "Амирхан Токтаров", "manager", [WH_1, WH_2, WH_3]),
    ("manager2@stockcontrol.local", "Айгуль Садыкова", "manager", [WH_1, WH_2, WH_3]),
    ("store1@stockcontrol.local", "Виктор Громов", "storekeeper", [WH_1, WH_2]),
    ("store2@stockcontrol.local", "Ерлан Нуртаев", "storekeeper", [WH_2, WH_3]),
    ("store3@stockcontrol.local", "Дмитрий Карпов", "storekeeper", [WH_1, WH_3]),
    ("store4@stockcontrol.local", "Талгат Ибраев", "storekeeper", [WH_1]),
    ("buyer1@stockcontrol.local", "Светлана Ли", "buyer", [WH_1, WH_2, WH_3]),
    ("buyer2@stockcontrol.local", "Бауыржан Алиев", "buyer", [WH_1, WH_2, WH_3]),
    ("emp1@stockcontrol.local", "Никита Соловьёв", "employee", [WH_1]),
    ("emp2@stockcontrol.local", "Динара Кенжебаева", "employee", [WH_2]),
    ("emp3@stockcontrol.local", "Роман Белов", "employee", [WH_3]),
    ("emp4@stockcontrol.local", "Жанна Муратова", "employee", [WH_1, WH_2]),
]

def api_req(url, method, headers, body=None):
    data = json.dumps(body).encode("utf-8") if body is not None else None
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=20) as resp:
            raw = resp.read().decode("utf-8")
            return resp.status, json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        raw = e.read().decode("utf-8")
        return e.code, raw

def main():
    supabase_url = os.environ.get("SUPABASE_URL") or input("SUPABASE_URL: ").strip().rstrip("/")
    service_key = os.environ.get("SUPABASE_SERVICE_ROLE_KEY") or getpass.getpass("SUPABASE_SERVICE_ROLE_KEY: ").strip()
    password = os.environ.get("TEST_USER_PASSWORD") or getpass.getpass("Пароль для тестовых аккаунтов: ").strip()

    auth_headers = {
        "apikey": service_key,
        "Authorization": f"Bearer {service_key}",
        "Content-Type": "application/json",
    }
    rest_headers = {
        **auth_headers,
        "Prefer": "resolution=merge-duplicates",
    }

    # First ensure warehouses exist if running before seed.sql
    wh_payload = [
        {"id": WH_1, "name": "Основной склад «Северный»", "address": "г. Павлодар, ул. Промышленная, 14"},
        {"id": WH_2, "name": "Строительный хаб «Южный»", "address": "г. Павлодар, ул. Ломова, 182/2"},
        {"id": WH_3, "name": "Сервисный склад «Центр»", "address": "г. Павлодар, пр. Назарбаева, 48"},
    ]
    api_req(f"{supabase_url}/rest/v1/warehouses", "POST", rest_headers, wh_payload)

    # Fetch existing users
    _, existing_resp = api_req(f"{supabase_url}/auth/v1/admin/users?per_page=200", "GET", auth_headers)
    existing_map = {}
    if isinstance(existing_resp, dict) and "users" in existing_resp:
        for u in existing_resp["users"]:
            existing_map[u["email"]] = u["id"]

    cred_lines = ["Email | Роль | ФИО | Пароль | Склады"]
    for email, full_name, role, whs in TEST_USERS:
        user_id = existing_map.get(email)
        if not user_id:
            status, res = api_req(
                f"{supabase_url}/auth/v1/admin/users",
                "POST",
                auth_headers,
                {
                    "email": email,
                    "password": password,
                    "email_confirm": True,
                    "user_metadata": {"full_name": full_name, "role": role},
                },
            )
            if status not in (200, 201):
                print(f"[ERROR] {email}: {status} {res}")
                continue
            user_id = res["id"]
            print(f"[CREATED] {email} ({role}) -> {user_id}")
        else:
            print(f"[EXISTS] {email} ({role}) -> {user_id}")

        api_req(
            f"{supabase_url}/rest/v1/profiles",
            "POST",
            rest_headers,
            {"id": user_id, "full_name": full_name, "role": role},
        )

        access_rows = [{"user_id": user_id, "warehouse_id": w} for w in whs]
        api_req(f"{supabase_url}/rest/v1/warehouse_access", "POST", rest_headers, access_rows)
        cred_lines.append(f"{email} | {role} | {full_name} | {password} | {len(whs)} склад(а)")

    with open("test_credentials.txt", "w", encoding="utf-8") as f:
        f.write("\n".join(cred_lines) + "\n")
    print("\nГотово! Данные сохранены локально в test_credentials.txt (добавлен в .gitignore).")

if __name__ == "__main__":
    main()
