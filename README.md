# SQL Server Data Warehouse & Sales Analytics

**Malhar Vala** · SQL Server 2017+ · T-SQL · SQL Server Management Studio

How much revenue comes from repeat buyers? Which best-selling products earn less per sales dollar than their peers? This project combines six CRM and ERP extracts into a sales warehouse and uses SQL to investigate customer retention, revenue growth and product profitability.

[Business insights](docs/business_insights.md) · [Data catalog](docs/data_catalog.md) · [Reporting views](analytics/06_reporting_views.sql) · [Quality checks](tests/)

## Findings from the sales extract

| Finding | Evidence | Decision |
|---|---|---|
| Repeat purchases drive sales | 6,864 of 18,473 buyers contributed 77.01% of eligible sales through 28 January 2014. | Test a win-back campaign against a holdout group. |
| Product history limits profitability analysis | 18,410 sales lines predate the first recorded product version. Another 19 lack a valid order date. | Keep those sales visible and withhold unsupported cost estimates. |
| The product report preserves unassigned sales | The [SSMS audit](tests/product_match_audit.sql) and report agreed on 18,429 lines worth 8,654,683. | Track both figures after each refresh. |

## From source files to business decisions

```mermaid
flowchart TD
    A["CRM · customers, products, sales"] --> C["Bronze · six source tables"]
    B["ERP · demographics, locations, categories"] --> C
    C --> D["Silver · clean records and align keys"]
    D --> E["Gold · customer and product dimensions"]
    D --> F["Gold · sales lines"]
    E --> F
    F --> G["Customer segments and repeat purchases"]
    F --> H["Product performance and margins"]
    G --> I["Business insights in Markdown"]
    H --> I
```

| Layer | What happens | What to verify |
|---|---|---|
| Bronze | Load six CSV files with `BULK INSERT` and time each table and the full batch. | Compare source and destination counts and review load errors. |
| Silver | Standardize customer attributes, align CRM and ERP keys, and prepare dated product records. | Preview staged counts, then check keys, dates and sales amounts after refresh. |
| Gold | Expose two dimensions and one sales fact through SQL views. | Reconcile sales lines and investigate unmatched or ambiguous dimension keys. |
| Reporting | Aggregate customer orders and product sales, then export a Markdown report. | Reconcile each report against its own source population. |

## Why the sales model keeps product history

A product can have several costs over its lifetime. Applying today's cost to an older sale could change the apparent profit on that sale. The [Gold views](scripts/gold/ddl_gold.sql) match the product number and order date to a single product version. If no version matches or several qualify, the sales line stays visible with an unresolved product key.

| Gold view | What one row represents |
|---|---|
| `gold.fact_sales` | One Silver sales line. Several lines can share an order number. |
| `gold.dim_customers` | One customer enriched with ERP attributes. |
| `gold.dim_products` | One dated product version with category and unit cost. |

The product report combines versions by category ID and product number. It withholds gross profit when any line lacks usable cost, quantity or sales amount. This keeps missing costs from appearing as zero-cost sales.

## Explore the analysis

| Business question | SQL |
|---|---|
| What periods, measures and customer records are available? | [01 · Explore Gold](analytics/01_gold_eda.sql) |
| How do sales change by month and year? | [02 · Sales trends](analytics/02_sales_trends.sql) |
| Which products contribute the most revenue? | [03 · Product performance](analytics/03_product_performance.sql) |
| Which buyers are recent, frequent or high spending? | [04 · RFM segmentation](analytics/04_customer_rfm.sql) |
| How often do customers return after their first observed purchase? | [05 · Monthly cohorts](analytics/05_customer_retention.sql) |
| How are customer and product metrics calculated? | [06 · Reporting views](analytics/06_reporting_views.sql) |
| Which segments and products deserve closer review? | [07 · Business insights](analytics/07_business_insights.sql) |
| How can the published report be refreshed? | [08 · Markdown export](analytics/08_export_insights.sql) |

### Example · Compare spending across customer segments

Run this query after installing the reporting views. Each customer contributes their eligible sales and order count. Dividing the totals gives every order equal weight.

```sql
USE DataWarehouse;
GO

SELECT
    segment,
    COUNT_BIG(*) AS buyers,
    SUM(frequency_orders) AS orders,
    SUM(monetary_value) AS sales,
    CAST(1.0 * SUM(monetary_value) / NULLIF(SUM(frequency_orders), 0)
         AS DECIMAL(24, 2)) AS avg_order_value
FROM gold.report_customers
GROUP BY segment
ORDER BY sales DESC, segment;
```

**Reading the results.** Repeat buyers have at least two eligible orders. Their spending includes the first purchase. Use the cohort analysis to measure returns over time. A month with no observed orders across the warehouse has unknown coverage, so it cannot establish zero retention.

## Run locally

Use SQL Server 2017 or later and SSMS. Run complete scripts in order so SSMS processes the `GO` batch separators. Use a development instance where you can create database objects and perform bulk imports.

> [!WARNING]
> Use the additive setup below. The original `scripts/init_database.sql` drops the entire existing database. The Bronze DDL also drops tables, and both refresh procedures replace existing rows. Use a development instance and skip table creation on an existing installation.

1. **Prepare the sources.** Download [the tutorial datasets](https://github.com/DataWithBaraa/sql-data-warehouse-project/tree/main/01_datasets). Keep `source_crm` and `source_erp` together. In `scripts/bronze/stored_procedure.sql`, replace the machine-specific prefix before those folders in all six imports. Give the SQL Server service account read access. The standalone `load_bronze.sql` is an alternative loader and is unnecessary for this procedure-based workflow.
2. **Initialize once.** Run [setup_warehouse.sql](scripts/setup_warehouse.sql) to create the database and any missing schemas. Stop if setup reports an error. It leaves existing tables and data in place.
3. **Load Bronze.** On first setup, run [ddl_bronze.sql](scripts/bronze/ddl_bronze.sql) and install [stored_procedure.sql](scripts/bronze/stored_procedure.sql) with your local paths. The DDL drops existing Bronze tables. Execute `EXEC bronze.load_bronze;` in `DataWarehouse`. Check all six source counts before continuing.
4. **Refresh Silver.** Run the table definitions in [scripts/silver](scripts/silver/) and install [proc_load_silver.sql](scripts/silver/proc_load_silver.sql). Run `EXEC silver.load_silver @preview = 1;` to inspect staged counts. Then run `EXEC silver.load_silver;` and review the Silver checks. Preview does not exercise target writes.
5. **Build Gold.** Run [ddl_gold.sql](scripts/gold/ddl_gold.sql), followed by the [Gold checks](tests/quality_checks_gold.sql). Investigate duplicate keys and unresolved matches before relying on the joins.
6. **Verify reporting.** Run [06_reporting_views.sql](analytics/06_reporting_views.sql), then [quality_checks_reports.sql](tests/quality_checks_reports.sql). Both reconciliation rows should show `PASS`. Review the second grid for missing cost inputs.
7. **Publish the analysis.** Run scripts 01–05 and 07 between refreshes. Run the [product match audit](tests/product_match_audit.sql) and review the reason counts. Use script 08 to generate fresh tables for [business_insights.md](docs/business_insights.md). Update the narrative and README figures for the same snapshot.

### Why the two sales totals can differ

The customer report accepts an order only when every line has a positive amount and all lines agree on one non-null buyer and date. It also requires a nonblank order number. The product report retains all lines, including unmatched products, and sums known amounts. Reconcile customer sales against eligible orders and product sales against all sales lines. Adding the two totals would double-count overlapping sales.

## Project background

Built by [Malhar Vala](https://github.com/Malharvala) as a learning project based on the [Data with Baraa SQL Data Warehouse project](https://github.com/DataWithBaraa/sql-data-warehouse-project) and its sample CRM and ERP data. This implementation includes historical product matching, cohort retention, customer segmentation, report reconciliation and a SQL-to-Markdown export.
