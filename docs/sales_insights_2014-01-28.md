# Sales, repeat purchases and product profitability

**Latest eligible order date · 28 January 2014**  
[SQL analysis](../analytics/07_business_insights.sql) · [Reporting views](../analytics/06_reporting_views.sql) · [Product match audit](../tests/product_match_audit.sql)

## Decision summary

Repeat buyers accounted for **37.16% of buyers and 77.01% of eligible sales**. Start with a controlled win-back test for the At risk segment, which had the largest share of historical sales. Before changing product prices, investigate the missing historical product records. Sales without a matching product version account for 29.48% of reconstructed revenue.

## Customer results

The SSMS results show **18,473 buyers**, **27,644 eligible orders** and **29,346,125 in eligible sales**. Average order value was **1,061.57**. Amounts use the source currency units.

Of those buyers, 6,864 placed at least two eligible orders and contributed 22,600,881 in sales, including their first orders. The remaining 11,609 buyers contributed 6,745,244. Buyers acquired late in the extract had less time to place another order. Use [monthly cohorts](../analytics/05_customer_retention.sql) to compare customers with equal follow-up time.

| RFM segment | Buyers | Eligible sales | Sales share | Average order value |
|---|---:|---:|---:|---:|
| At risk | 3,364 | 10,872,079 | 37.05% | 1,910.40 |
| Champions | 2,058 | 9,155,010 | 31.20% | 1,847.26 |
| Loyal buyers | 2,697 | 5,517,217 | 18.80% | 830.53 |
| Recent first-time buyers | 4,147 | 2,244,366 | 7.65% | 541.20 |
| Inactive one-order buyers | 4,029 | 711,709 | 2.43% | 176.65 |
| High spenders | 287 | 519,514 | 1.77% | 1,810.15 |
| Other active buyers | 1,891 | 326,230 | 1.11% | 172.52 |
| **Total** | **18,473** | **29,346,125** | **100%** | **1,061.57** |

The segment counts and sales reconcile to the customer totals. Displayed percentages are rounded. Recency, frequency and monetary value (RFM) describe historical purchases. The At risk label does not establish churn or predict how much revenue can be recovered.

**Proposed test.** Randomly assign eligible At risk buyers to a reminder or a holdout group. Compare 60-day purchase rates and sales per assigned buyer. Check campaign costs and margin coverage before expanding the campaign.

## What product margins can support

The SSMS results show 18,429 unassigned lines with 8,654,683 in sales. Costs are unavailable for these lines, so an overall gross margin would be misleading. The following comparisons cover selected assigned products only.

| Category | Sales lines | Sales | Gross profit | Gross margin |
|---|---:|---:|---:|---:|
| BI_RB | 5,458 | 9,237,769 | 3,649,438 | 39.51% |
| BI_MB | 4,000 | 8,285,548 | 3,908,191 | 47.17% |

BI_MB earned **258,753 more gross profit** than BI_RB on **952,221 less revenue**. Its margin was 7.66 percentage points higher. Compare unit costs and product mix before shifting inventory between categories. Missing historical sales could change the comparison.

In AC_BC, the WB-H098 water bottle earned a 60.00% margin versus 62.86% for its eligible peers. Its 2.86 percentage point gap warrants a cost review. This product also has incomplete history, so the observed gap alone cannot justify a price change.

## Why sales were unassigned

A separate calculation on the upstream [CRM source files](https://github.com/DataWithBaraa/sql-data-warehouse-project/tree/main/01_datasets/source_crm) reproduced the SSMS unassigned totals using the Silver date and sales rules. Confirm the breakdown on the local warehouse with the linked audit.

| Source reconstruction | Sales lines | Known sales |
|---|---:|---:|
| Order predates first available product version | 18,410 | 8,649,691 |
| Missing or invalid order date | 19 | 4,992 |
| **Unassigned** | **18,429** | **8,654,683** |
| Matched to a product version | 41,969 | 20,701,567 |
| **All sales lines** | **60,398** | **29,356,250** |

Unassigned lines represent 30.51% of lines and 29.48% of all known sales. For example, order SO51178 includes WB-H098 on 28 December 2012. Its first available product version starts on 1 July 2013. Applying that later cost to the earlier order would require an assumption about historical pricing.

**Recommended action.** Request earlier product records and verify the meaning of the effective dates. Recover invalid order dates from the source where possible. Keep unresolved costs unknown until evidence supports a correction. After a refresh, rerun the [report checks](../tests/quality_checks_reports.sql) and compare the unassigned counts and sales.

## Reconciliation notes

The customer report accepts complete orders with a nonblank order number, one buyer, one date and positive amounts on every line. Product analysis retains all lines. The 10,125 difference between reconstructed all-line sales and eligible customer sales reflects the different inclusion rules. Unassigned product sales can still belong to eligible customer orders. Never add these two revenue totals.
