{# ===========================================================================
   Macro : cents_to_dollars
   ===========================================================================
   Convertit un montant en cents (INTEGER) vers dollars (NUMBER avec 2 decimal).
   Exemple : Stripe stocke les amounts en cents, on veut afficher en dollars.

   Usage :
     SELECT
         payment_id,
         {{ cents_to_dollars('amount_cents') }} AS amount_dollars
     FROM {{ ref('stg_stripe__payments') }}
   =========================================================================== #}

{% macro cents_to_dollars(column_name, decimal_places=2) %}
    ROUND(({{ column_name }} / 100.0)::NUMBER(38, {{ decimal_places }}), {{ decimal_places }})
{% endmacro %}
