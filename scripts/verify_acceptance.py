#!/usr/bin/env python3
"""
Автоматическая проверка приёмочных испытаний на живом проекте Supabase:
1. RLS: сотрудник (emp1) НЕ видит закупочные цены (product_costs) и чужие заявки (emp2).
2. Идемпотентность: повторный вызов perform_stock_movement с тем же operation_id не дублирует запись.
3. Конкурентное списание: два одновременных потока списывают по 7 при остатке 10 -> один успех (остаток 3), второй отказ!
"""
import os
import json
import uuid
import getpass
import urllib.request
import urllib.error
import concurrent.futures

def req_json(url, method, headers, body=None):
    data = json.dumps(body).encode("utf-8") if body is not None else None
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            raw = r.read().decode("utf-8")
            return r.status, json.loads(raw) if raw else None
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8")

def login(base_url, anon_key, email, password):
    status, data = req_json(
        f"{base_url}/auth/v1/token?grant_type=password",
        "POST",
        {"apikey": anon_key, "Content-Type": "application/json"},
        {"email": email, "password": password},
    )
    assert status == 200, f"Login failed for {email}: {data}"
    return data["access_token"], data["user"]["id"]

def main():
    base_url = os.environ.get("SUPABASE_URL") or input("SUPABASE_URL: ").strip().rstrip("/")
    anon_key = os.environ.get("SUPABASE_ANON_KEY") or input("SUPABASE_ANON_KEY: ").strip()
    password = os.environ.get("TEST_USER_PASSWORD") or getpass.getpass("Пароль тестовых аккаунтов: ").strip()

    emp_token, emp_id = login(base_url, anon_key, "emp1@stockcontrol.local", password)
    emp_headers = {"apikey": anon_key, "Authorization": f"Bearer {emp_token}", "Content-Type": "application/json"}

    # Test 1: Employee cannot read product_costs
    st, costs = req_json(f"{base_url}/rest/v1/product_costs?select=*", "GET", emp_headers)
    print(f"[RLS product_costs] status={st}, rows={len(costs) if isinstance(costs, list) else costs}")
    assert isinstance(costs, list) and len(costs) == 0, "Employee must NOT read product_costs!"

    # Test 2: Employee sees only own requests
    _, reqs = req_json(f"{base_url}/rest/v1/requests?select=id,author_id", "GET", emp_headers)
    foreign = [r for r in reqs if r["author_id"] != emp_id]
    print(f"[RLS requests] own_or_visible={len(reqs)}, foreign={len(foreign)}")
    assert len(foreign) == 0, "Employee must NOT see foreign requests!"

    # Test 3: Storekeeper idempotency & concurrency test
    sk_token, _ = login(base_url, anon_key, "store1@stockcontrol.local", password)
    sk_headers = {"apikey": anon_key, "Authorization": f"Bearer {sk_token}", "Content-Type": "application/json"}

    # Pick a product with sufficient balance on WH1 or receipt 10 units to SC-099
    _, prods = req_json(f"{base_url}/rest/v1/products?sku=eq.SC-099&select=id", "GET", sk_headers)
    _, whs = req_json(f"{base_url}/rest/v1/warehouses?order=name.asc&select=id,name", "GET", sk_headers)
    prod_id = prods[0]["id"]
    wh_id = whs[0]["id"]

    # Check current balance and top up or drain so we can test 10 -> 2x7
    _, bals = req_json(f"{base_url}/rest/v1/stock_balances?product_id=eq.{prod_id}&warehouse_id=eq.{wh_id}", "GET", sk_headers)
    cur_qty = float(bals[0]["quantity"]) if bals else 0.0
    if cur_qty > 10:
        req_json(f"{base_url}/rest/v1/rpc/perform_stock_movement", "POST", sk_headers, {
            "p_operation_id": str(uuid.uuid4()), "p_type": "issue", "p_product_id": prod_id,
            "p_warehouse_from_id": wh_id, "p_warehouse_to_id": None, "p_quantity": cur_qty - 10,
            "p_recipient": "Тест-подготовка"
        })
    elif cur_qty < 10:
        req_json(f"{base_url}/rest/v1/rpc/perform_stock_movement", "POST", sk_headers, {
            "p_operation_id": str(uuid.uuid4()), "p_type": "receipt", "p_product_id": prod_id,
            "p_warehouse_from_id": None, "p_warehouse_to_id": wh_id, "p_quantity": 10 - cur_qty,
            "p_reason": "Тест-подготовка"
        })

    # Idempotency check
    idem_op = str(uuid.uuid4())
    r1 = req_json(f"{base_url}/rest/v1/rpc/perform_stock_movement", "POST", sk_headers, {
        "p_operation_id": idem_op, "p_type": "receipt", "p_product_id": prod_id,
        "p_warehouse_from_id": None, "p_warehouse_to_id": wh_id, "p_quantity": 1, "p_reason": "Идемпотентность"
    })
    r2 = req_json(f"{base_url}/rest/v1/rpc/perform_stock_movement", "POST", sk_headers, {
        "p_operation_id": idem_op, "p_type": "receipt", "p_product_id": prod_id,
        "p_warehouse_from_id": None, "p_warehouse_to_id": wh_id, "p_quantity": 1, "p_reason": "Идемпотентность"
    })
    print(f"[Idempotency] first={r1}, second={r2}")
    assert r2[1]["idempotent_replay"] is True

    # Bring back to 10, then launch 2 concurrent issues of 7
    req_json(f"{base_url}/rest/v1/rpc/perform_stock_movement", "POST", sk_headers, {
        "p_operation_id": str(uuid.uuid4()), "p_type": "issue", "p_product_id": prod_id,
        "p_warehouse_from_id": wh_id, "p_warehouse_to_id": None, "p_quantity": 1, "p_recipient": "Сброс до 10"
    })

    def fire_issue():
        return req_json(f"{base_url}/rest/v1/rpc/perform_stock_movement", "POST", sk_headers, {
            "p_operation_id": str(uuid.uuid4()), "p_type": "issue", "p_product_id": prod_id,
            "p_warehouse_from_id": wh_id, "p_warehouse_to_id": None, "p_quantity": 7, "p_recipient": "Гонка потоков"
        })

    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        f1 = pool.submit(fire_issue)
        f2 = pool.submit(fire_issue)
        res1, res2 = f1.result(), f2.result()

    statuses = sorted([res1[0], res2[0]])
    print(f"[Concurrency 10 - 7 - 7] HTTP statuses={statuses}")
    _, after_bals = req_json(f"{base_url}/rest/v1/stock_balances?product_id=eq.{prod_id}&warehouse_id=eq.{wh_id}", "GET", sk_headers)
    print(f"[Concurrency final balance] {after_bals[0]['quantity']}")
    assert statuses[0] == 200 and statuses[1] >= 400 and float(after_bals[0]["quantity"]) == 3.0
    print("\nВСЕ АВТОПРОВЕРКИ ПРОЙДЕНЫ УСПЕШНО!")

if __name__ == "__main__":
    main()
