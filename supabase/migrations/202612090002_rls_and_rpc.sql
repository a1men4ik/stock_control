-- StockControl: Политики RLS и атомарные транзакционные RPC-функции

-- Вспомогательные функции для RLS (SECURITY DEFINER исключает рекурсию)
CREATE OR REPLACE FUNCTION public.current_user_role()
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT role FROM public.profiles WHERE id = auth.uid();
$$;

CREATE OR REPLACE FUNCTION public.has_warehouse_access(p_warehouse_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT (
        public.current_user_role() = 'manager'
        OR EXISTS (
            SELECT 1 FROM public.warehouse_access
            WHERE user_id = auth.uid() AND warehouse_id = p_warehouse_id
        )
    );
$$;

-- Включаем RLS на всех 16 таблицах
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.warehouses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.products ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_costs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.warehouse_access ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.stock_balances ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.stock_movements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.suppliers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.purchase_orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.purchase_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inventory_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inventory_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.request_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_log ENABLE ROW LEVEL SECURITY;

-- 1. profiles
CREATE POLICY profiles_select ON public.profiles FOR SELECT TO authenticated
USING (id = auth.uid() OR public.current_user_role() IN ('manager', 'storekeeper', 'buyer'));

CREATE POLICY profiles_update_self ON public.profiles FOR UPDATE TO authenticated
USING (id = auth.uid() OR public.current_user_role() = 'manager')
WITH CHECK (id = auth.uid() OR public.current_user_role() = 'manager');

-- 2. warehouses & categories & products (справочники доступны всем авторизованным на чтение)
CREATE POLICY warehouses_select ON public.warehouses FOR SELECT TO authenticated
USING (public.has_warehouse_access(id));

CREATE POLICY warehouses_manage ON public.warehouses FOR ALL TO authenticated
USING (public.current_user_role() = 'manager')
WITH CHECK (public.current_user_role() = 'manager');

CREATE POLICY categories_select ON public.categories FOR SELECT TO authenticated USING (true);
CREATE POLICY categories_manage ON public.categories FOR ALL TO authenticated
USING (public.current_user_role() IN ('manager', 'buyer'))
WITH CHECK (public.current_user_role() IN ('manager', 'buyer'));

CREATE POLICY products_select ON public.products FOR SELECT TO authenticated USING (true);
CREATE POLICY products_manage ON public.products FOR ALL TO authenticated
USING (public.current_user_role() IN ('manager', 'buyer'))
WITH CHECK (public.current_user_role() IN ('manager', 'buyer'));

-- 3. product_costs: ТОЛЬКО manager и buyer! Сотрудник и кладовщик не имеют доступа через API
CREATE POLICY product_costs_select ON public.product_costs FOR SELECT TO authenticated
USING (public.current_user_role() IN ('manager', 'buyer'));

CREATE POLICY product_costs_manage ON public.product_costs FOR ALL TO authenticated
USING (public.current_user_role() IN ('manager', 'buyer'))
WITH CHECK (public.current_user_role() IN ('manager', 'buyer'));

-- 4. warehouse_access
CREATE POLICY warehouse_access_select ON public.warehouse_access FOR SELECT TO authenticated
USING (user_id = auth.uid() OR public.current_user_role() = 'manager');

CREATE POLICY warehouse_access_manage ON public.warehouse_access FOR ALL TO authenticated
USING (public.current_user_role() = 'manager')
WITH CHECK (public.current_user_role() = 'manager');

-- 5. stock_balances
CREATE POLICY stock_balances_select ON public.stock_balances FOR SELECT TO authenticated
USING (public.has_warehouse_access(warehouse_id));

-- 6. stock_movements (неизменяемая история: только SELECT, вставка через RPC)
CREATE POLICY stock_movements_select ON public.stock_movements FOR SELECT TO authenticated
USING (
    (warehouse_from_id IS NOT NULL AND public.has_warehouse_access(warehouse_from_id))
    OR (warehouse_to_id IS NOT NULL AND public.has_warehouse_access(warehouse_to_id))
);

-- 7. suppliers
CREATE POLICY suppliers_select ON public.suppliers FOR SELECT TO authenticated
USING (public.current_user_role() IN ('manager', 'buyer', 'storekeeper'));

CREATE POLICY suppliers_manage ON public.suppliers FOR ALL TO authenticated
USING (public.current_user_role() IN ('manager', 'buyer'))
WITH CHECK (public.current_user_role() IN ('manager', 'buyer'));

-- 8. purchase_orders & purchase_items
CREATE POLICY purchase_orders_select ON public.purchase_orders FOR SELECT TO authenticated
USING (
    public.current_user_role() IN ('manager', 'buyer')
    OR (public.current_user_role() = 'storekeeper' AND public.has_warehouse_access(warehouse_id))
);

CREATE POLICY purchase_orders_manage ON public.purchase_orders FOR ALL TO authenticated
USING (public.current_user_role() IN ('manager', 'buyer'))
WITH CHECK (public.current_user_role() IN ('manager', 'buyer'));

CREATE POLICY purchase_items_select ON public.purchase_items FOR SELECT TO authenticated
USING (
    EXISTS (
        SELECT 1 FROM public.purchase_orders po
        WHERE po.id = purchase_order_id
        AND (
            public.current_user_role() IN ('manager', 'buyer')
            OR (public.current_user_role() = 'storekeeper' AND public.has_warehouse_access(po.warehouse_id))
        )
    )
);

CREATE POLICY purchase_items_manage ON public.purchase_items FOR ALL TO authenticated
USING (public.current_user_role() IN ('manager', 'buyer'))
WITH CHECK (public.current_user_role() IN ('manager', 'buyer'));

-- 9. inventory_sessions & inventory_items
CREATE POLICY inventory_sessions_select ON public.inventory_sessions FOR SELECT TO authenticated
USING (
    public.current_user_role() IN ('manager', 'storekeeper')
    AND public.has_warehouse_access(warehouse_id)
);

CREATE POLICY inventory_sessions_insert ON public.inventory_sessions FOR INSERT TO authenticated
WITH CHECK (
    public.current_user_role() IN ('manager', 'storekeeper')
    AND public.has_warehouse_access(warehouse_id)
);

CREATE POLICY inventory_sessions_update ON public.inventory_sessions FOR UPDATE TO authenticated
USING (
    public.current_user_role() IN ('manager', 'storekeeper')
    AND public.has_warehouse_access(warehouse_id)
)
WITH CHECK (
    public.current_user_role() IN ('manager', 'storekeeper')
    AND public.has_warehouse_access(warehouse_id)
);

CREATE POLICY inventory_items_select ON public.inventory_items FOR SELECT TO authenticated
USING (
    EXISTS (
        SELECT 1 FROM public.inventory_sessions s
        WHERE s.id = session_id
        AND public.current_user_role() IN ('manager', 'storekeeper')
        AND public.has_warehouse_access(s.warehouse_id)
    )
);

CREATE POLICY inventory_items_manage ON public.inventory_items FOR ALL TO authenticated
USING (
    EXISTS (
        SELECT 1 FROM public.inventory_sessions s
        WHERE s.id = session_id
        AND s.status IN ('draft', 'pending_approval')
        AND public.current_user_role() IN ('manager', 'storekeeper')
        AND public.has_warehouse_access(s.warehouse_id)
    )
)
WITH CHECK (
    EXISTS (
        SELECT 1 FROM public.inventory_sessions s
        WHERE s.id = session_id
        AND s.status IN ('draft', 'pending_approval')
        AND public.current_user_role() IN ('manager', 'storekeeper')
        AND public.has_warehouse_access(s.warehouse_id)
    )
);

-- 10. requests & request_items: сотрудник видит ТОЛЬКО свои заявки!
CREATE POLICY requests_select ON public.requests FOR SELECT TO authenticated
USING (
    author_id = auth.uid()
    OR (
        public.current_user_role() IN ('manager', 'storekeeper', 'buyer')
        AND public.has_warehouse_access(warehouse_id)
    )
);

CREATE POLICY requests_insert ON public.requests FOR INSERT TO authenticated
WITH CHECK (
    author_id = auth.uid()
    AND status = 'new'
    AND public.has_warehouse_access(warehouse_id)
);

CREATE POLICY requests_update ON public.requests FOR UPDATE TO authenticated
USING (
    public.current_user_role() IN ('manager', 'storekeeper')
    AND public.has_warehouse_access(warehouse_id)
)
WITH CHECK (
    public.current_user_role() IN ('manager', 'storekeeper')
    AND public.has_warehouse_access(warehouse_id)
);

CREATE POLICY request_items_select ON public.request_items FOR SELECT TO authenticated
USING (
    EXISTS (
        SELECT 1 FROM public.requests r
        WHERE r.id = request_id
        AND (
            r.author_id = auth.uid()
            OR (
                public.current_user_role() IN ('manager', 'storekeeper', 'buyer')
                AND public.has_warehouse_access(r.warehouse_id)
            )
        )
    )
);

CREATE POLICY request_items_insert ON public.request_items FOR INSERT TO authenticated
WITH CHECK (
    EXISTS (
        SELECT 1 FROM public.requests r
        WHERE r.id = request_id AND r.author_id = auth.uid() AND r.status = 'new'
    )
);

-- 11. audit_log
CREATE POLICY audit_log_select ON public.audit_log FOR SELECT TO authenticated
USING (public.current_user_role() = 'manager');

-- Storage Policies
CREATE POLICY storage_product_images_read ON storage.objects FOR SELECT TO public
USING (bucket_id = 'product-images');

CREATE POLICY storage_product_images_write ON storage.objects FOR INSERT TO authenticated
WITH CHECK (bucket_id = 'product-images' AND public.current_user_role() IN ('manager', 'buyer'));

CREATE POLICY storage_invoices_read ON storage.objects FOR SELECT TO authenticated
USING (bucket_id = 'invoices' AND public.current_user_role() IN ('manager', 'storekeeper', 'buyer'));

CREATE POLICY storage_invoices_write ON storage.objects FOR INSERT TO authenticated
WITH CHECK (bucket_id = 'invoices' AND public.current_user_role() IN ('manager', 'storekeeper', 'buyer'));

-- =====================================================================
-- АТОМАРНЫЕ RPC-ФУНКЦИИ (PL/pgSQL)
-- =====================================================================

-- 1. Проведение складской операции (receipt, issue, write_off, return, transfer)
CREATE OR REPLACE FUNCTION public.perform_stock_movement(
    p_operation_id UUID,
    p_type TEXT,
    p_product_id UUID,
    p_warehouse_from_id UUID,
    p_warehouse_to_id UUID,
    p_quantity NUMERIC,
    p_recipient TEXT DEFAULT NULL,
    p_reason TEXT DEFAULT NULL,
    p_related_movement_id UUID DEFAULT NULL,
    p_document_url TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_role TEXT;
    v_existing RECORD;
    v_balance_from NUMERIC;
    v_related RECORD;
    v_movement_id UUID;
    v_first_wh UUID;
    v_second_wh UUID;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Требуется авторизация';
    END IF;

    SELECT role INTO v_role FROM public.profiles WHERE id = v_uid;
    IF v_role NOT IN ('manager', 'storekeeper') THEN
        RAISE EXCEPTION 'Недостаточно прав для проведения складских операций (роль: %)', v_role;
    END IF;

    -- Идемпотентность по operation_id
    SELECT * INTO v_existing FROM public.stock_movements WHERE operation_id = p_operation_id;
    IF FOUND THEN
        RETURN jsonb_build_object(
            'movement_id', v_existing.id,
            'operation_id', v_existing.operation_id,
            'idempotent_replay', true
        );
    END IF;

    IF p_quantity IS NULL OR p_quantity <= 0 THEN
        RAISE EXCEPTION 'Количество должно быть больше нуля';
    END IF;

    IF p_type NOT IN ('receipt', 'issue', 'write_off', 'return', 'transfer') THEN
        RAISE EXCEPTION 'Недопустимый тип операции: %', p_type;
    END IF;

    -- Валидация складов и обязательных полей по типу операции
    IF p_type = 'receipt' THEN
        IF p_warehouse_to_id IS NULL THEN
            RAISE EXCEPTION 'Для приёмки укажите склад-получатель';
        END IF;
        IF NOT public.has_warehouse_access(p_warehouse_to_id) THEN
            RAISE EXCEPTION 'Нет доступа к выбранному складу';
        END IF;
    ELSIF p_type = 'issue' THEN
        IF p_warehouse_from_id IS NULL OR NULLIF(trim(COALESCE(p_recipient, '')), '') IS NULL THEN
            RAISE EXCEPTION 'Для выдачи укажите склад и получателя';
        END IF;
        IF NOT public.has_warehouse_access(p_warehouse_from_id) THEN
            RAISE EXCEPTION 'Нет доступа к выбранному складу';
        END IF;
    ELSIF p_type = 'write_off' THEN
        IF p_warehouse_from_id IS NULL OR NULLIF(trim(COALESCE(p_reason, '')), '') IS NULL THEN
            RAISE EXCEPTION 'Для списания обязательна причина';
        END IF;
        IF NOT public.has_warehouse_access(p_warehouse_from_id) THEN
            RAISE EXCEPTION 'Нет доступа к выбранному складу';
        END IF;
    ELSIF p_type = 'return' THEN
        IF p_warehouse_to_id IS NULL OR p_related_movement_id IS NULL THEN
            RAISE EXCEPTION 'Для возврата укажите склад и исходную выдачу';
        END IF;
        IF NOT public.has_warehouse_access(p_warehouse_to_id) THEN
            RAISE EXCEPTION 'Нет доступа к выбранному складу';
        END IF;
        SELECT * INTO v_related FROM public.stock_movements WHERE id = p_related_movement_id;
        IF NOT FOUND OR v_related.type <> 'issue' OR v_related.product_id <> p_product_id THEN
            RAISE EXCEPTION 'Указанная выдача не найдена или не соответствует товару';
        END IF;
    ELSIF p_type = 'transfer' THEN
        IF p_warehouse_from_id IS NULL OR p_warehouse_to_id IS NULL OR p_warehouse_from_id = p_warehouse_to_id THEN
            RAISE EXCEPTION 'Для перемещения выберите два разных склада';
        END IF;
        IF NOT public.has_warehouse_access(p_warehouse_from_id) OR NOT public.has_warehouse_access(p_warehouse_to_id) THEN
            RAISE EXCEPTION 'Нет доступа к одному из складов перемещения';
        END IF;
    END IF;

    -- Проверяем, что позиции в инвентаризации не заблокированы (pending_approval)
    IF EXISTS (
        SELECT 1 FROM public.inventory_sessions s
        JOIN public.inventory_items ii ON ii.session_id = s.id
        WHERE s.status = 'pending_approval'
        AND ii.product_id = p_product_id
        AND s.warehouse_id IN (p_warehouse_from_id, p_warehouse_to_id)
    ) THEN
        RAISE EXCEPTION 'Позиция участвует в инвентаризации, ожидающей подтверждения';
    END IF;

    -- Создаём строки остатков при необходимости и блокируем в детерминированном порядке
    IF p_warehouse_to_id IS NOT NULL THEN
        INSERT INTO public.stock_balances (product_id, warehouse_id, quantity, min_quantity)
        VALUES (p_product_id, p_warehouse_to_id, 0, 0)
        ON CONFLICT (product_id, warehouse_id) DO NOTHING;
    END IF;

    IF p_type = 'transfer' THEN
        IF p_warehouse_from_id < p_warehouse_to_id THEN
            v_first_wh := p_warehouse_from_id;
            v_second_wh := p_warehouse_to_id;
        ELSE
            v_first_wh := p_warehouse_to_id;
            v_second_wh := p_warehouse_from_id;
        END IF;

        PERFORM 1 FROM public.stock_balances WHERE product_id = p_product_id AND warehouse_id = v_first_wh FOR UPDATE;
        PERFORM 1 FROM public.stock_balances WHERE product_id = p_product_id AND warehouse_id = v_second_wh FOR UPDATE;
    END IF;

    IF p_warehouse_from_id IS NOT NULL THEN
        SELECT quantity INTO v_balance_from
        FROM public.stock_balances
        WHERE product_id = p_product_id AND warehouse_id = p_warehouse_from_id
        FOR UPDATE;

        IF NOT FOUND OR v_balance_from < p_quantity THEN
            RAISE EXCEPTION 'Недостаточно остатка на складе (доступно: %, запрошено: %)', COALESCE(v_balance_from, 0), p_quantity;
        END IF;

        UPDATE public.stock_balances
        SET quantity = quantity - p_quantity,
            version = version + 1,
            updated_at = now()
        WHERE product_id = p_product_id AND warehouse_id = p_warehouse_from_id;
    END IF;

    IF p_warehouse_to_id IS NOT NULL THEN
        UPDATE public.stock_balances
        SET quantity = quantity + p_quantity,
            version = version + 1,
            updated_at = now()
        WHERE product_id = p_product_id AND warehouse_id = p_warehouse_to_id;
    END IF;

    INSERT INTO public.stock_movements (
        operation_id, type, product_id, warehouse_from_id, warehouse_to_id,
        quantity, author_id, recipient, reason, related_movement_id, document_url
    ) VALUES (
        p_operation_id, p_type, p_product_id, p_warehouse_from_id, p_warehouse_to_id,
        p_quantity, v_uid, p_recipient, p_reason, p_related_movement_id, p_document_url
    ) RETURNING id INTO v_movement_id;

    INSERT INTO public.audit_log (actor_id, action, entity, entity_id, payload)
    VALUES (v_uid, 'stock_movement_' || p_type, 'stock_movements', v_movement_id, jsonb_build_object(
        'operation_id', p_operation_id,
        'product_id', p_product_id,
        'quantity', p_quantity
    ));

    RETURN jsonb_build_object(
        'movement_id', v_movement_id,
        'operation_id', p_operation_id,
        'idempotent_replay', false
    );
END;
$$;

-- 2. Выдача по одобренной заявке сотрудника (защита от повторной выдачи)
CREATE OR REPLACE FUNCTION public.issue_employee_request(
    p_request_id UUID,
    p_operation_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_role TEXT;
    v_req RECORD;
    v_item RECORD;
    v_author_name TEXT;
    v_item_op_id UUID;
    v_idx INT := 0;
BEGIN
    SELECT role INTO v_role FROM public.profiles WHERE id = v_uid;
    IF v_role NOT IN ('manager', 'storekeeper') THEN
        RAISE EXCEPTION 'Выдача по заявке доступна только кладовщику или руководителю';
    END IF;

    SELECT * INTO v_req FROM public.requests WHERE id = p_request_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заявка не найдена';
    END IF;

    IF v_req.issue_operation_id = p_operation_id THEN
        RETURN jsonb_build_object('request_id', p_request_id, 'status', v_req.status, 'idempotent_replay', true);
    END IF;

    IF v_req.status <> 'approved' THEN
        RAISE EXCEPTION 'Выдать можно только одобренную заявку (текущий статус: %)', v_req.status;
    END IF;

    IF NOT public.has_warehouse_access(v_req.warehouse_id) THEN
        RAISE EXCEPTION 'Нет доступа к складу заявки';
    END IF;

    SELECT full_name INTO v_author_name FROM public.profiles WHERE id = v_req.author_id;

    FOR v_item IN
        SELECT * FROM public.request_items WHERE request_id = p_request_id ORDER BY product_id
    LOOP
        v_idx := v_idx + 1;
        v_item_op_id := md5(p_operation_id::text || ':' || v_idx::text)::uuid;
        PERFORM public.perform_stock_movement(
            v_item_op_id,
            'issue',
            v_item.product_id,
            v_req.warehouse_id,
            NULL,
            v_item.quantity,
            COALESCE(v_author_name, 'Сотрудник'),
            'Выдача по заявке ' || v_req.request_number,
            NULL,
            NULL
        );
    END LOOP;

    UPDATE public.requests
    SET status = 'issued',
        issued_by = v_uid,
        issued_at = now(),
        issue_operation_id = p_operation_id
    WHERE id = p_request_id;

    RETURN jsonb_build_object('request_id', p_request_id, 'status', 'issued', 'idempotent_replay', false);
END;
$$;

-- 3. Приёмка по заказу поставщику
CREATE OR REPLACE FUNCTION public.receive_purchase_order(
    p_order_id UUID,
    p_items JSONB,
    p_operation_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_role TEXT;
    v_order RECORD;
    v_elem JSONB;
    v_pi RECORD;
    v_qty NUMERIC;
    v_idx INT := 0;
    v_item_op_id UUID;
    v_all_received BOOLEAN;
BEGIN
    SELECT role INTO v_role FROM public.profiles WHERE id = v_uid;
    IF v_role NOT IN ('manager', 'storekeeper', 'buyer') THEN
        RAISE EXCEPTION 'Недостаточно прав для приёмки закупки';
    END IF;

    SELECT * INTO v_order FROM public.purchase_orders WHERE id = p_order_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заказ поставщику не найден';
    END IF;

    IF v_order.status NOT IN ('ordered', 'partially_received') THEN
        RAISE EXCEPTION 'Приёмка невозможна для статуса: %', v_order.status;
    END IF;

    IF NOT public.has_warehouse_access(v_order.warehouse_id) THEN
        RAISE EXCEPTION 'Нет доступа к складу заказа';
    END IF;

    FOR v_elem IN SELECT * FROM jsonb_array_elements(p_items)
    LOOP
        v_qty := (v_elem->>'receive_qty')::NUMERIC;
        IF v_qty <= 0 THEN
            CONTINUE;
        END IF;

        SELECT * INTO v_pi
        FROM public.purchase_items
        WHERE purchase_order_id = p_order_id AND product_id = (v_elem->>'product_id')::UUID
        FOR UPDATE;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Позиция не найдена в заказе';
        END IF;

        IF v_pi.received_qty + v_qty > v_pi.ordered_qty THEN
            RAISE EXCEPTION 'Нельзя принять больше заказанного количества';
        END IF;

        v_idx := v_idx + 1;
        v_item_op_id := md5(p_operation_id::text || ':po:' || v_idx::text)::uuid;

        -- Для выполнения perform_stock_movement от имени снабженца допускаем приёмку через прямое обновление, если роль buyer:
        IF NOT EXISTS (SELECT 1 FROM public.stock_movements WHERE operation_id = v_item_op_id) THEN
            INSERT INTO public.stock_balances (product_id, warehouse_id, quantity, min_quantity)
            VALUES (v_pi.product_id, v_order.warehouse_id, 0, 0)
            ON CONFLICT (product_id, warehouse_id) DO NOTHING;

            UPDATE public.stock_balances
            SET quantity = quantity + v_qty,
                version = version + 1,
                updated_at = now()
            WHERE product_id = v_pi.product_id AND warehouse_id = v_order.warehouse_id;

            INSERT INTO public.stock_movements (
                operation_id, type, product_id, warehouse_to_id, quantity, author_id, reason
            ) VALUES (
                v_item_op_id, 'receipt', v_pi.product_id, v_order.warehouse_id, v_qty, v_uid,
                'Приёмка по заказу ' || v_order.order_number
            );
        END IF;

        UPDATE public.purchase_items
        SET received_qty = received_qty + v_qty
        WHERE id = v_pi.id;
    END LOOP;

    SELECT NOT EXISTS (
        SELECT 1 FROM public.purchase_items
        WHERE purchase_order_id = p_order_id AND received_qty < ordered_qty
    ) INTO v_all_received;

    UPDATE public.purchase_orders
    SET status = CASE WHEN v_all_received THEN 'received' ELSE 'partially_received' END
    WHERE id = p_order_id;

    RETURN jsonb_build_object(
        'order_id', p_order_id,
        'status', CASE WHEN v_all_received THEN 'received' ELSE 'partially_received' END
    );
END;
$$;

-- 4. Создание сессии инвентаризации с фиксацией версии остатков
CREATE OR REPLACE FUNCTION public.create_inventory_session(
    p_warehouse_id UUID,
    p_items JSONB
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_role TEXT;
    v_session_id UUID;
    v_elem JSONB;
    v_bal RECORD;
BEGIN
    SELECT role INTO v_role FROM public.profiles WHERE id = v_uid;
    IF v_role NOT IN ('manager', 'storekeeper') OR NOT public.has_warehouse_access(p_warehouse_id) THEN
        RAISE EXCEPTION 'Недостаточно прав для проведения инвентаризации';
    END IF;

    INSERT INTO public.inventory_sessions (warehouse_id, status, created_by)
    VALUES (p_warehouse_id, 'pending_approval', v_uid)
    RETURNING id INTO v_session_id;

    FOR v_elem IN SELECT * FROM jsonb_array_elements(p_items)
    LOOP
        SELECT quantity, version INTO v_bal
        FROM public.stock_balances
        WHERE warehouse_id = p_warehouse_id AND product_id = (v_elem->>'product_id')::UUID;

        INSERT INTO public.inventory_items (session_id, product_id, expected_qty, actual_qty, balance_version)
        VALUES (
            v_session_id,
            (v_elem->>'product_id')::UUID,
            COALESCE(v_bal.quantity, 0),
            (v_elem->>'actual_qty')::NUMERIC,
            COALESCE(v_bal.version, 1)
        );
    END LOOP;

    RETURN v_session_id;
END;
$$;

-- 5. Подтверждение инвентаризации руководителем (один раз, с проверкой версии остатков)
CREATE OR REPLACE FUNCTION public.confirm_inventory_session(
    p_session_id UUID,
    p_operation_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_role TEXT;
    v_sess RECORD;
    v_item RECORD;
    v_bal RECORD;
    v_diff NUMERIC;
    v_idx INT := 0;
    v_op_id UUID;
BEGIN
    SELECT role INTO v_role FROM public.profiles WHERE id = v_uid;
    IF v_role <> 'manager' THEN
        RAISE EXCEPTION 'Подтверждать инвентаризацию может только руководитель';
    END IF;

    SELECT * INTO v_sess FROM public.inventory_sessions WHERE id = p_session_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Сессия инвентаризации не найдена';
    END IF;

    IF v_sess.approval_operation_id = p_operation_id THEN
        RETURN jsonb_build_object('session_id', p_session_id, 'status', v_sess.status, 'idempotent_replay', true);
    END IF;

    IF v_sess.status <> 'pending_approval' THEN
        RAISE EXCEPTION 'Инвентаризация уже обработана (статус: %)', v_sess.status;
    END IF;

    FOR v_item IN
        SELECT * FROM public.inventory_items WHERE session_id = p_session_id ORDER BY product_id
    LOOP
        SELECT * INTO v_bal
        FROM public.stock_balances
        WHERE warehouse_id = v_sess.warehouse_id AND product_id = v_item.product_id
        FOR UPDATE;

        IF FOUND AND v_bal.version <> v_item.balance_version THEN
            RAISE EXCEPTION 'Остатки по товару изменились за время пересчёта. Требуется повторный пересчёт.';
        END IF;

        v_diff := v_item.actual_qty - v_item.expected_qty;
        IF v_diff <> 0 THEN
            v_idx := v_idx + 1;
            v_op_id := md5(p_operation_id::text || ':inv:' || v_idx::text)::uuid;

            IF NOT FOUND THEN
                INSERT INTO public.stock_balances (product_id, warehouse_id, quantity, min_quantity, version)
                VALUES (v_item.product_id, v_sess.warehouse_id, v_item.actual_qty, 0, 2);
            ELSE
                UPDATE public.stock_balances
                SET quantity = v_item.actual_qty,
                    version = version + 1,
                    updated_at = now()
                WHERE id = v_bal.id;
            END IF;

            INSERT INTO public.stock_movements (
                operation_id, type, product_id,
                warehouse_from_id, warehouse_to_id,
                quantity, author_id, reason
            ) VALUES (
                v_op_id, 'adjustment', v_item.product_id,
                CASE WHEN v_diff < 0 THEN v_sess.warehouse_id ELSE NULL END,
                CASE WHEN v_diff > 0 THEN v_sess.warehouse_id ELSE NULL END,
                ABS(v_diff),
                v_uid,
                'Корректировка по инвентаризации (' || CASE WHEN v_diff > 0 THEN '+' || v_diff::text ELSE v_diff::text END || ')'
            );
        END IF;
    END LOOP;

    UPDATE public.inventory_sessions
    SET status = 'approved',
        approved_by = v_uid,
        approved_at = now(),
        approval_operation_id = p_operation_id
    WHERE id = p_session_id;

    INSERT INTO public.audit_log (actor_id, action, entity, entity_id, payload)
    VALUES (v_uid, 'inventory_approved', 'inventory_sessions', p_session_id, jsonb_build_object('adjustments', v_idx));

    RETURN jsonb_build_object('session_id', p_session_id, 'status', 'approved', 'adjustments', v_idx, 'idempotent_replay', false);
END;
$$;

-- 6. Алгоритм расчёта рекомендаций по закупке (строго за 30 календарных дней, без перемещений)
CREATE OR REPLACE FUNCTION public.get_purchase_recommendations(
    p_warehouse_id UUID DEFAULT NULL,
    p_period_days INT DEFAULT 7
)
RETURNS TABLE (
    product_id UUID,
    sku TEXT,
    product_name TEXT,
    unit TEXT,
    warehouse_id UUID,
    warehouse_name TEXT,
    current_stock NUMERIC,
    safety_stock NUMERIC,
    avg_daily_consumption NUMERIC,
    expected_incoming NUMERIC,
    recommended_qty NUMERIC,
    purchase_price NUMERIC
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_role TEXT := public.current_user_role();
BEGIN
    IF v_role NOT IN ('manager', 'buyer') THEN
        RAISE EXCEPTION 'Рекомендации по закупкам доступны только руководителю и снабженцу';
    END IF;

    RETURN QUERY
    WITH consumption_30d AS (
        SELECT
            sm.product_id,
            sm.warehouse_from_id AS warehouse_id,
            SUM(sm.quantity) / 30.0 AS avg_daily
        FROM public.stock_movements sm
        WHERE sm.type IN ('issue', 'write_off')
          AND sm.created_at >= (now() - interval '30 days')
        GROUP BY sm.product_id, sm.warehouse_from_id
    ),
    incoming_orders AS (
        SELECT
            po.warehouse_id,
            pi.product_id,
            SUM(pi.ordered_qty - pi.received_qty) AS expected_qty
        FROM public.purchase_orders po
        JOIN public.purchase_items pi ON pi.purchase_order_id = po.id
        WHERE po.status IN ('ordered', 'partially_received')
        GROUP BY po.warehouse_id, pi.product_id
    ),
    calc AS (
        SELECT
            p.id AS product_id,
            p.sku,
            p.name AS product_name,
            p.unit,
            w.id AS warehouse_id,
            w.name AS warehouse_name,
            sb.quantity AS current_stock,
            sb.min_quantity AS safety_stock,
            ROUND(COALESCE(c.avg_daily, 0), 2) AS avg_daily_consumption,
            COALESCE(io.expected_qty, 0) AS expected_incoming,
            (COALESCE(c.avg_daily, 0) * p_period_days + sb.min_quantity - sb.quantity - COALESCE(io.expected_qty, 0)) AS raw_rec,
            COALESCE(pc.purchase_price, 0) AS purchase_price
        FROM public.stock_balances sb
        JOIN public.products p ON p.id = sb.product_id
        JOIN public.warehouses w ON w.id = sb.warehouse_id
        LEFT JOIN public.product_costs pc ON pc.product_id = p.id
        LEFT JOIN consumption_30d c ON c.product_id = sb.product_id AND c.warehouse_id = sb.warehouse_id
        LEFT JOIN incoming_orders io ON io.product_id = sb.product_id AND io.warehouse_id = sb.warehouse_id
        WHERE (p_warehouse_id IS NULL OR sb.warehouse_id = p_warehouse_id)
          AND public.has_warehouse_access(sb.warehouse_id)
    )
    SELECT
        c.product_id,
        c.sku,
        c.product_name,
        c.unit,
        c.warehouse_id,
        c.warehouse_name,
        c.current_stock,
        c.safety_stock,
        c.avg_daily_consumption,
        c.expected_incoming,
        CASE
            WHEN c.raw_rec <= 0 THEN 0
            WHEN c.unit IN ('шт', 'уп', 'компл') THEN CEIL(c.raw_rec)
            ELSE ROUND(c.raw_rec, 2)
        END AS recommended_qty,
        c.purchase_price
    FROM calc c
    ORDER BY recommended_qty DESC, c.current_stock ASC;
END;
$$;

-- 7. Аналитический Dashboard руководителя (все расчёты из БД)
CREATE OR REPLACE FUNCTION public.get_dashboard_summary(
    p_warehouse_id UUID DEFAULT NULL,
    p_days INT DEFAULT 7
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_role TEXT := public.current_user_role();
    v_total_value NUMERIC := 0;
    v_total_positions INT := 0;
    v_deficit_count INT := 0;
    v_out_of_stock INT := 0;
    v_series JSONB;
BEGIN
    SELECT
        COALESCE(SUM(sb.quantity * CASE WHEN v_role IN ('manager', 'buyer') THEN COALESCE(pc.purchase_price, 0) ELSE 0 END), 0),
        COUNT(DISTINCT sb.product_id),
        COUNT(*) FILTER (WHERE sb.quantity < sb.min_quantity),
        COUNT(*) FILTER (WHERE sb.quantity = 0)
    INTO v_total_value, v_total_positions, v_deficit_count, v_out_of_stock
    FROM public.stock_balances sb
    LEFT JOIN public.product_costs pc ON pc.product_id = sb.product_id
    WHERE (p_warehouse_id IS NULL OR sb.warehouse_id = p_warehouse_id)
      AND public.has_warehouse_access(sb.warehouse_id);

    WITH days AS (
        SELECT generate_series(
            current_date - (GREATEST(p_days, 1) - 1),
            current_date,
            interval '1 day'
        )::date AS d
    ),
    agg AS (
        SELECT
            sm.created_at::date AS d,
            COALESCE(SUM(sm.quantity) FILTER (WHERE sm.type IN ('receipt', 'return') OR (sm.type = 'adjustment' AND sm.warehouse_to_id IS NOT NULL)), 0) AS incoming,
            COALESCE(SUM(sm.quantity) FILTER (WHERE sm.type IN ('issue', 'write_off') OR (sm.type = 'adjustment' AND sm.warehouse_from_id IS NOT NULL)), 0) AS outgoing
        FROM public.stock_movements sm
        WHERE sm.created_at::date >= current_date - (GREATEST(p_days, 1) - 1)
          AND (
              p_warehouse_id IS NULL
              OR sm.warehouse_from_id = p_warehouse_id
              OR sm.warehouse_to_id = p_warehouse_id
          )
        GROUP BY sm.created_at::date
    )
    SELECT jsonb_agg(
        jsonb_build_object(
            'date', days.d,
            'label', CASE EXTRACT(ISODOW FROM days.d)
                WHEN 1 THEN 'Пн' WHEN 2 THEN 'Вт' WHEN 3 THEN 'Ср'
                WHEN 4 THEN 'Чт' WHEN 5 THEN 'Пт' WHEN 6 THEN 'Сб' ELSE 'Вс'
            END,
            'incoming', COALESCE(agg.incoming, 0),
            'outgoing', COALESCE(agg.outgoing, 0)
        ) ORDER BY days.d
    ) INTO v_series
    FROM days
    LEFT JOIN agg ON agg.d = days.d;

    RETURN jsonb_build_object(
        'total_value', ROUND(v_total_value, 2),
        'total_positions', v_total_positions,
        'to_purchase', v_deficit_count,
        'out_of_stock', v_out_of_stock,
        'series', COALESCE(v_series, '[]'::jsonb)
    );
END;
$$;
