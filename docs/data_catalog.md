# Gold data catalog

SQL Server · DataWarehouse · Malhar Vala

![Sales star schema](star_schema.png)

## Reading the model

The three views reflect the latest committed Silver data. Read them from the same snapshot. Keys reuse source IDs and are logical relationships without enforced database constraints. The fact view has no unique line ID. Repeated rows can be valid.

| Dimension | Fact column | Power BI relationship |
|---|---|---|
| `gold.dim_customers.customer_key` | `fact_sales.customer_key` | One to many, filter from customers to sales |
| `gold.dim_products.product_key` | `fact_sales.product_key` | One to many, filter from products to sales |

A customer key must match exactly one CRM ID. A product must match the sales product number and the order date must fall between its inclusive start and end dates. An open end accepts later dates. Missing order dates yield `MISSING_DATE`. Zero candidates yield `UNMATCHED`, multiple candidates yield `AMBIGUOUS`, and one yields `MATCHED`. Unresolved rows retain source identifiers and amounts.

For example, if a new product version begins on 1 July, a 30 June purchase uses the prior version. Joining on product number alone can duplicate revenue. Joining only to open versions can give old sales the wrong cost.

ERP lookups use a row only when its key occurs once. Missing or repeated keys leave the associated attributes unavailable. Column types below are logical types. Text includes SQL Server character types.

## `gold.dim_customers`

**One row per CRM customer.** c = silver.crm_cust_info, d = silver.erp_cust_az12, l = silver.erp_loc_a101

| Column | Type | Source or rule | Meaning |
|---|---|---|---|
| `customer_key` | int | c.cst_id | Unique CRM ID used for the fact relationship. |
| `customer_number` | text | c.cst_key | Business identifier for ERP enrichment. |
| `first_name` | text | c.cst_firstname | Cleaned given name. |
| `last_name` | text | c.cst_lastname | Cleaned family name. |
| `country` | text | l.cntry | Customer location. A missing or ambiguous lookup yields NULL. |
| `marital_status` | text | c.cst_marital_status | Married, Single or n/a. |
| `gender` | text | c.cst_gndr + d.gen | Use a known CRM value first, then ERP, then n/a. |
| `birthdate` | date | d.bdate | Birth date when available from a unique ERP record. |
| `create_date` | date | c.cst_create_date | Customer record creation date in CRM. |

## `gold.fact_sales`

**One row per sales order line.** s = silver.crm_sales_details. Lookups use both Gold dimensions.

| Column | Type | Source or rule | Meaning |
|---|---|---|---|
| `order_number` | text | s.sls_ord_num | Order identifier shared by one or more lines. |
| `product_key` | int | Product lookup | Version ID for a unique dated match. Otherwise NULL. |
| `customer_key` | int | Customer lookup | CRM ID for a unique customer match. Otherwise NULL. |
| `order_date` | date | s.sls_order_dt | Date used to resolve the historical product version. |
| `shipping_date` | date | s.sls_ship_dt | Reported shipping date. |
| `due_date` | date | s.sls_due_dt | Expected due date. |
| `sales_amount` | int | s.sls_sales | Cleaned gross line amount. Sum once per line. |
| `quantity` | int | s.sls_quantity | Units on the sales line. Review nonpositive values. |
| `price` | int | s.sls_price | Unit selling price. Do not sum across orders. |
| `source_product_number` | text | s.sls_prd_key | Product number for tracing an unresolved version. |
| `source_customer_id` | int | s.sls_cust_id | Original customer ID retained for investigation. |
| `product_status` | text | Product lookup | MATCHED, UNMATCHED, AMBIGUOUS or MISSING_DATE. |
| `customer_status` | text | Customer lookup | MATCHED, UNMATCHED or AMBIGUOUS. |

## `gold.dim_products`

**One row per product version.** p = silver.crm_prd_info, e = silver.erp_px_cat_g1v2

| Column | Type | Source or rule | Meaning |
|---|---|---|---|
| `product_key` | int | p.prd_id | Unique CRM ID for a product version. |
| `product_number` | text | p.prd_key | Business identifier that can repeat across versions. |
| `product_name` | text | p.prd_nm | Product description for this version. |
| `category_id` | text | p.cat_id | Category key used to look up ERP labels. |
| `category` | text | e.cat | High-level product group. |
| `subcategory` | text | e.subcat | More specific product group. |
| `maintenance` | text | e.maintenance | Yes or No when a unique category is available. |
| `cost` | int | p.prd_cost | Unit cost for this version. Unknown cost stays NULL. |
| `product_line` | text | p.prd_line | Product family such as Road or Mountain. |
| `start_date` | date | p.prd_start_dt | First day of the version, inclusive. |
| `end_date` | date | p.prd_end_dt | Final day, inclusive. NULL means no recorded end. |
| `is_open_ended` | int | p.prd_end_dt | 1 when the end date is NULL, else 0. Does not check the start date. |

## Reporting rules

| Metric | Calculation | Interpretation |
|---|---|---|
| Revenue | `SUM(CAST(sales_amount AS BIGINT))` | Gross amount from Silver. Confirm the currency before displaying a symbol. NULL amounts are excluded. |
| Units sold | `SUM(CAST(quantity AS BIGINT))` | Total units across lines. |
| Orders | `COUNT_BIG(DISTINCT order_number)` | Counts known order numbers once within the selected scope. Category totals can overlap. |
| Sales lines | `COUNT_BIG(*)` | Counts all rows, including unresolved lines. |
| Average order value | Revenue for known orders divided by their distinct count | Exclude missing order numbers from both terms. Check incomplete amounts first and guard against a zero denominator. |

## First analysis

How much revenue could disappear if a report used inner joins to both dimensions? Run this in DataWarehouse. Each sales line enters exactly one bucket, even if both keys are missing.

```sql
SELECT
    CASE WHEN customer_key IS NULL OR product_key IS NULL
         THEN 'Unresolved' ELSE 'Matched' END AS match_group,
    COUNT_BIG(*) AS sales_lines,
    SUM(CAST(sales_amount AS BIGINT)) AS revenue,
    COUNT_BIG(*) - COUNT_BIG(sales_amount) AS missing_amounts
FROM gold.fact_sales
GROUP BY CASE WHEN customer_key IS NULL OR product_key IS NULL
              THEN 'Unresolved' ELSE 'Matched' END;
```

## Before publishing a dashboard

1. Run [the Gold view definitions](../scripts/gold/ddl_gold.sql) after a successful Silver load.
2. Run [the 11 Gold checks](../tests/quality_checks_gold.sql) between refreshes. Confirm that dimension keys are unique and Silver and Gold agree on sales lines, distinct orders, units, revenue and missing amounts.
3. Inspect the status breakdown and unresolved lines. Preserve unmatched sales with left joins. Show them as unassigned in category reporting.
4. Keep personal data such as customer names and birth dates out of public screenshots. Use aggregated examples.

[Edit the model in Draw.io](star_schema.drawio)
