{% macro bootstrap_raw_sources() %}
    {# Ensure first CI deployments have coherent RAW inputs before Airflow ingestion runs. #}
    {% set database = target.database %}

    {% set statements = [
        "CREATE SCHEMA IF NOT EXISTS " ~ database ~ ".RAW",

        "CREATE TABLE IF NOT EXISTS " ~ database ~ ".RAW.USER (
            user_id VARCHAR,
            raw VARIANT,
            dt_current_timestamp TIMESTAMP_NTZ
        )",
        "ALTER TABLE " ~ database ~ ".RAW.USER ADD COLUMN IF NOT EXISTS user_id VARCHAR",
        "ALTER TABLE " ~ database ~ ".RAW.USER ADD COLUMN IF NOT EXISTS raw VARIANT",
        "ALTER TABLE " ~ database ~ ".RAW.USER ADD COLUMN IF NOT EXISTS dt_current_timestamp TIMESTAMP_NTZ",

        "CREATE TABLE IF NOT EXISTS " ~ database ~ ".RAW.COMPANY (
            company_id VARCHAR,
            raw VARIANT,
            dt_current_timestamp TIMESTAMP_NTZ
        )",
        "ALTER TABLE " ~ database ~ ".RAW.COMPANY ADD COLUMN IF NOT EXISTS company_id VARCHAR",
        "ALTER TABLE " ~ database ~ ".RAW.COMPANY ADD COLUMN IF NOT EXISTS raw VARIANT",
        "ALTER TABLE " ~ database ~ ".RAW.COMPANY ADD COLUMN IF NOT EXISTS dt_current_timestamp TIMESTAMP_NTZ",

        "CREATE TABLE IF NOT EXISTS " ~ database ~ ".RAW.COMMERCE (
            order_id VARCHAR,
            customer_id VARCHAR,
            company_id VARCHAR,
            product_name VARCHAR,
            product_category VARCHAR,
            product_sku VARCHAR,
            quantity NUMBER(10, 0),
            unit_price_cents NUMBER(38, 0),
            total_amount_cents NUMBER(38, 0),
            currency_code VARCHAR,
            order_status VARCHAR,
            order_date TIMESTAMP_NTZ,
            shipped_date TIMESTAMP_NTZ,
            delivered_date TIMESTAMP_NTZ,
            dt_current_timestamp TIMESTAMP_NTZ
        )",
        "ALTER TABLE " ~ database ~ ".RAW.COMMERCE ADD COLUMN IF NOT EXISTS order_id VARCHAR",
        "ALTER TABLE " ~ database ~ ".RAW.COMMERCE ADD COLUMN IF NOT EXISTS customer_id VARCHAR",
        "ALTER TABLE " ~ database ~ ".RAW.COMMERCE ADD COLUMN IF NOT EXISTS company_id VARCHAR",
        "ALTER TABLE " ~ database ~ ".RAW.COMMERCE ADD COLUMN IF NOT EXISTS product_name VARCHAR",
        "ALTER TABLE " ~ database ~ ".RAW.COMMERCE ADD COLUMN IF NOT EXISTS product_category VARCHAR",
        "ALTER TABLE " ~ database ~ ".RAW.COMMERCE ADD COLUMN IF NOT EXISTS product_sku VARCHAR",
        "ALTER TABLE " ~ database ~ ".RAW.COMMERCE ADD COLUMN IF NOT EXISTS quantity NUMBER(10, 0)",
        "ALTER TABLE " ~ database ~ ".RAW.COMMERCE ADD COLUMN IF NOT EXISTS unit_price_cents NUMBER(38, 0)",
        "ALTER TABLE " ~ database ~ ".RAW.COMMERCE ADD COLUMN IF NOT EXISTS total_amount_cents NUMBER(38, 0)",
        "ALTER TABLE " ~ database ~ ".RAW.COMMERCE ADD COLUMN IF NOT EXISTS currency_code VARCHAR",
        "ALTER TABLE " ~ database ~ ".RAW.COMMERCE ADD COLUMN IF NOT EXISTS order_status VARCHAR",
        "ALTER TABLE " ~ database ~ ".RAW.COMMERCE ADD COLUMN IF NOT EXISTS order_date TIMESTAMP_NTZ",
        "ALTER TABLE " ~ database ~ ".RAW.COMMERCE ADD COLUMN IF NOT EXISTS shipped_date TIMESTAMP_NTZ",
        "ALTER TABLE " ~ database ~ ".RAW.COMMERCE ADD COLUMN IF NOT EXISTS delivered_date TIMESTAMP_NTZ",
        "ALTER TABLE " ~ database ~ ".RAW.COMMERCE ADD COLUMN IF NOT EXISTS dt_current_timestamp TIMESTAMP_NTZ",

        "CREATE TABLE IF NOT EXISTS " ~ database ~ ".RAW.STRIPE (
            payment_id VARCHAR,
            order_id VARCHAR,
            amount NUMBER(38, 0),
            currency VARCHAR,
            fee NUMBER(38, 0),
            payment_status VARCHAR,
            payment_method VARCHAR,
            card_brand VARCHAR,
            card_last4 VARCHAR,
            payment_date TIMESTAMP_NTZ,
            refund_date TIMESTAMP_NTZ,
            is_refunded BOOLEAN,
            refund_amount NUMBER(38, 0),
            dt_current_timestamp TIMESTAMP_NTZ
        )",
        "ALTER TABLE " ~ database ~ ".RAW.STRIPE ADD COLUMN IF NOT EXISTS payment_id VARCHAR",
        "ALTER TABLE " ~ database ~ ".RAW.STRIPE ADD COLUMN IF NOT EXISTS order_id VARCHAR",
        "ALTER TABLE " ~ database ~ ".RAW.STRIPE ADD COLUMN IF NOT EXISTS amount NUMBER(38, 0)",
        "ALTER TABLE " ~ database ~ ".RAW.STRIPE ADD COLUMN IF NOT EXISTS currency VARCHAR",
        "ALTER TABLE " ~ database ~ ".RAW.STRIPE ADD COLUMN IF NOT EXISTS fee NUMBER(38, 0)",
        "ALTER TABLE " ~ database ~ ".RAW.STRIPE ADD COLUMN IF NOT EXISTS payment_status VARCHAR",
        "ALTER TABLE " ~ database ~ ".RAW.STRIPE ADD COLUMN IF NOT EXISTS payment_method VARCHAR",
        "ALTER TABLE " ~ database ~ ".RAW.STRIPE ADD COLUMN IF NOT EXISTS card_brand VARCHAR",
        "ALTER TABLE " ~ database ~ ".RAW.STRIPE ADD COLUMN IF NOT EXISTS card_last4 VARCHAR",
        "ALTER TABLE " ~ database ~ ".RAW.STRIPE ADD COLUMN IF NOT EXISTS payment_date TIMESTAMP_NTZ",
        "ALTER TABLE " ~ database ~ ".RAW.STRIPE ADD COLUMN IF NOT EXISTS refund_date TIMESTAMP_NTZ",
        "ALTER TABLE " ~ database ~ ".RAW.STRIPE ADD COLUMN IF NOT EXISTS is_refunded BOOLEAN",
        "ALTER TABLE " ~ database ~ ".RAW.STRIPE ADD COLUMN IF NOT EXISTS refund_amount NUMBER(38, 0)",
        "ALTER TABLE " ~ database ~ ".RAW.STRIPE ADD COLUMN IF NOT EXISTS dt_current_timestamp TIMESTAMP_NTZ",

        "INSERT INTO " ~ database ~ ".RAW.USER (
            user_id, raw, dt_current_timestamp
        )
        SELECT
            'user_demo_001',
            OBJECT_CONSTRUCT(
                'email', 'alex.demo@example.com',
                'firstName', 'Alex',
                'lastName', 'Demo',
                'gender', 'NB',
                'phone', '+14165550100',
                'address', OBJECT_CONSTRUCT(
                    'street', '100 King St W',
                    'city', 'Toronto',
                    'state', 'ON',
                    'zipCode', 'M5X1A9',
                    'country', 'CA'
                ),
                'registeredAt', '2026-01-15T09:00:00Z',
                'birthDate', '1990-04-12',
                'tags', ARRAY_CONSTRUCT('demo', 'ci')
            ),
            CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
        WHERE NOT EXISTS (
            SELECT 1 FROM " ~ database ~ ".RAW.USER WHERE user_id = 'user_demo_001'
        )",

        "INSERT INTO " ~ database ~ ".RAW.COMPANY (
            company_id, raw, dt_current_timestamp
        )
        SELECT
            'company_demo_001',
            OBJECT_CONSTRUCT(
                'name', 'MCS Demo Company',
                'industry', 'Automotive Services',
                'size', '11-50',
                'website', 'https://example.com',
                'phone', '+14165550101',
                'email', 'ops@example.com',
                'address', OBJECT_CONSTRUCT(
                    'street', '200 Bay St',
                    'city', 'Toronto',
                    'state', 'ON',
                    'zipCode', 'M5J2J2',
                    'country', 'CA'
                ),
                'revenue', 1250000,
                'foundedYear', 2018,
                'registeredAt', '2026-01-16T10:00:00Z'
            ),
            CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
        WHERE NOT EXISTS (
            SELECT 1 FROM " ~ database ~ ".RAW.COMPANY WHERE company_id = 'company_demo_001'
        )",

        "INSERT INTO " ~ database ~ ".RAW.COMMERCE (
            order_id,
            customer_id,
            company_id,
            product_name,
            product_category,
            product_sku,
            quantity,
            unit_price_cents,
            total_amount_cents,
            currency_code,
            order_status,
            order_date,
            shipped_date,
            delivered_date,
            dt_current_timestamp
        )
        SELECT
            'order_demo_001',
            'user_demo_001',
            'company_demo_001',
            'Windshield replacement',
            'glass',
            'MCS-GLASS-001',
            1,
            45000,
            45000,
            'CAD',
            'delivered',
            '2026-03-01 09:30:00'::TIMESTAMP_NTZ,
            '2026-03-02 11:00:00'::TIMESTAMP_NTZ,
            '2026-03-03 16:15:00'::TIMESTAMP_NTZ,
            CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
        WHERE NOT EXISTS (
            SELECT 1 FROM " ~ database ~ ".RAW.COMMERCE WHERE order_id = 'order_demo_001'
        )",

        "INSERT INTO " ~ database ~ ".RAW.STRIPE (
            payment_id,
            order_id,
            amount,
            currency,
            fee,
            payment_status,
            payment_method,
            card_brand,
            card_last4,
            payment_date,
            refund_date,
            is_refunded,
            refund_amount,
            dt_current_timestamp
        )
        SELECT
            'pay_demo_001',
            'order_demo_001',
            45000,
            'CAD',
            1350,
            'succeeded',
            'card',
            'visa',
            '4242',
            '2026-03-01 09:32:00'::TIMESTAMP_NTZ,
            NULL,
            FALSE,
            0,
            CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
        WHERE NOT EXISTS (
            SELECT 1 FROM " ~ database ~ ".RAW.STRIPE WHERE payment_id = 'pay_demo_001'
        )"
    ] %}

    {% if execute %}
        {% for statement in statements %}
            {% do run_query(statement) %}
        {% endfor %}
    {% endif %}
{% endmacro %}
