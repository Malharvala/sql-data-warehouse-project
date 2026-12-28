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

**SSMS reconciliation · PASS.** The audit independently counted 18,429 unassigned lines and 8,654,683 in sales. Both values matched the product report exactly. This confirms the report retained the sales. The missing cost history still prevents a complete gross margin calculation.

The two exception counts and sales amounts below come from the local audit. The matched and all-line totals come from a separate reconstruction using the [CRM source files](https://github.com/DataWithBaraa/sql-data-warehouse-project/tree/main/01_datasets/source_crm).

| Product match status | Sales lines | Known sales |
|---|---:|---:|
| Order predates first available product version | 18,410 | 8,649,691 |
| Missing or invalid order date | 19 | 4,992 |
| **Unassigned** | **18,429** | **8,654,683** |
| Matched to a product version | 41,969 | 20,701,567 |
| **All sales lines** | **60,398** | **29,356,250** |

Unassigned lines represent 30.51% of lines and 29.48% of all known sales. For example, order SO51178 includes WB-H098 on 28 December 2012. Its first available product version starts on 1 July 2013. Applying that later cost to the earlier order would require an assumption about historical pricing.

**Where to start.** Product BK-R93R-62 accounts for 166 affected lines worth 593,948. Its affected sales span 29 December 2010 through 30 June 2011. The first recorded version starts on 1 July 2011. Check whether an earlier product record is available before assigning any cost to these sales.

**Recommended action.** Request earlier product records and verify the meaning of the effective dates. Recover invalid order dates from the source where possible. Keep unresolved costs unknown until evidence supports a correction. After a refresh, rerun the [report checks](../tests/quality_checks_reports.sql) and compare the unassigned counts and sales.

## Reconciliation notes

The customer report accepts complete orders with a nonblank order number, one buyer, one date and positive amounts on every line. Product analysis retains all lines. The 10,125 difference between reconstructed all-line sales and eligible customer sales reflects the different inclusion rules. Unassigned product sales can still belong to eligible customer orders. Never add these two revenue totals.

# Appendix — SQL Generated Reports

## Warehouse results
Through 2014-01-28, 18473 buyers placed 27644 eligible orders worth 29346125. Average order value was 1061.57. The 6864 repeat buyers represented 37.16% of buyers and contributed 22600881 (77.01% of sales).
### Customer segments by sales
| Segment | Buyers | Sales | Share | Average order | Suggested test |
|---|---:|---:|---:|---:|---|
| At risk | 3364 | 10872079 | 37.05% | 1910.40 | Test a win-back message and measure incremental orders. |
| Champions | 2058 | 9155010 | 31.20% | 1847.26 | Test early access and compare repeat spending. |
| Loyal buyers | 2697 | 5517217 | 18.80% | 830.53 | Test complementary products and track gross profit per buyer. |
| Recent first-time buyers | 4147 | 2244366 | 7.65% | 541.20 | Test a follow-up and track second purchases. |
| Inactive one-order buyers | 4029 | 711709 | 2.43% | 176.65 | Test a low-cost reminder before offering discounts. |
| High spenders | 287 | 519514 | 1.77% | 1810.15 | Test premium recommendations and track profit per buyer. |
| Other active buyers | 1891 | 326230 | 1.11% | 172.52 | Compare purchase frequency by first purchase month. |
### Category profitability
| Category ID | Known sales | Uncosted lines | Cost coverage | Gross profit | Margin | Follow-up |
|---|---:|---:|---:|---:|---:|---|
| Unassigned | 8654683 | 18429 | 0.00% | N/A | N/A | Resolve unmatched product versions. |
| BI_RB | 9237769 | 0 | 100.00% | 3649438 | 39.51% | Compare category profit with sales volume. |
| BI_MB | 8285548 | 0 | 100.00% | 3908191 | 47.17% | Compare category profit with sales volume. |
| BI_TB | 2422888 | 0 | 100.00% | 916859 | 37.84% | Compare category profit with sales volume. |
| AC_HE | 225400 | 0 | 100.00% | 139021 | 61.68% | Compare category profit with sales volume. |
| AC_TT | 141163 | 0 | 100.00% | 88800 | 62.91% | Compare category profit with sales volume. |
| CL_JE | 136580 | 0 | 100.00% | 38061 | 27.87% | Compare category profit with sales volume. |
| CL_SH | 40740 | 0 | 100.00% | 25608 | 62.86% | Compare category profit with sales volume. |
| CL_GL | 34296 | 0 | 100.00% | 20854 | 60.81% | Compare category profit with sales volume. |
| AC_BC | 33387 | 0 | 100.00% | 20631 | 61.79% | Compare category profit with sales volume. |
| AC_FE | 27148 | 0 | 100.00% | 17276 | 63.64% | Compare category profit with sales volume. |
| AC_HP | 23540 | 0 | 100.00% | 14552 | 61.82% | Compare category profit with sales volume. |
| CL_VE | 22976 | 0 | 100.00% | 14360 | 62.50% | Compare category profit with sales volume. |
| AC_BR | 22680 | 0 | 100.00% | 14175 | 62.50% | Compare category profit with sales volume. |
| AC_BS | 20670 | 0 | 100.00% | 13000 | 62.89% | Compare category profit with sales volume. |
| CL_CA | 19710 | 0 | 100.00% | 6158 | 31.24% | Compare category profit with sales volume. |
| AC_CL | 4192 | 0 | 100.00% | 2620 | 62.50% | Compare category profit with sales volume. |
| CL_SO | 2880 | 0 | 100.00% | 1920 | 66.67% | Compare category profit with sales volume. |
### Sales leaders and peer margins
| Category ID | Rank | Product | Sales | Margin | Peer margin | Gap (pp) | Follow-up |
|---|---:|---|---:|---:|---:|---:|---|
| AC_BC | 1 | Water Bottle - 30 oz. | 12445 | 60.00% | 62.86% | -2.86 | Review discounts and supplier costs. |
| AC_BC | 2 | Mountain Bottle Cage | 11960 | 60.00% | 62.79% | -2.79 | Review discounts and supplier costs. |
| AC_BC | 3 | Road Bottle Cage | 8982 | 66.67% | 60.00% | 6.67 | Check stock availability before testing a promotion. |
| AC_BR | 1 | Hitch Rack - 4-Bike | 22680 | 62.50% | N/A | N/A | No eligible peer. Compare with prior periods. |
| AC_BS | 1 | All-Purpose Bike Stand | 20670 | 62.89% | N/A | N/A | No eligible peer. Compare with prior periods. |
| AC_CL | 1 | Bike Wash - Dissolver | 4192 | 62.50% | N/A | N/A | No eligible peer. Compare with prior periods. |
| AC_FE | 1 | Fender Set - Mountain | 27148 | 63.64% | N/A | N/A | No eligible peer. Compare with prior periods. |
| AC_HE | 1 | Sport-100 Helmet- Red | 78050 | 61.70% | 61.66% | 0.04 | Check stock availability before testing a promotion. |
| AC_HE | 2 | Sport-100 Helmet- Blue | 74375 | 61.70% | 61.67% | 0.03 | Check stock availability before testing a promotion. |
| AC_HE | 3 | Sport-100 Helmet- Black | 72975 | 61.63% | 61.70% | -0.07 | Review discounts and supplier costs. |
| AC_HP | 1 | Hydration Pack - 70 oz. | 23540 | 61.82% | N/A | N/A | No eligible peer. Compare with prior periods. |
| AC_TT | 1 | HL Mountain Tire | 28490 | 62.86% | 62.92% | -0.06 | Review discounts and supplier costs. |
| AC_TT | 2 | ML Mountain Tire | 19710 | 63.33% | 62.84% | 0.49 | Check stock availability before testing a promotion. |
| AC_TT | 3 | Touring Tire | 16849 | 62.07% | 63.02% | -0.95 | Review discounts and supplier costs. |
| BI_MB | 1 | Mountain-200 Black- 46 | 1209534 | 47.86% | 47.05% | 0.81 | Check stock availability before testing a promotion. |
| BI_MB | 2 | Mountain-200 Black- 42 | 1203306 | 47.69% | 47.08% | 0.61 | Check stock availability before testing a promotion. |
| BI_MB | 3 | Mountain-200 Silver- 38 | 1200637 | 47.61% | 47.09% | 0.52 | Check stock availability before testing a promotion. |
| BI_RB | 1 | Road-150 Red- 48 | 658352 | 39.32% | 39.52% | -0.20 | Review discounts and supplier costs. |
| BI_RB | 2 | Road-150 Red- 52 | 608260 | 39.32% | 39.52% | -0.20 | Review discounts and supplier costs. |
| BI_RB | 3 | Road-150 Red- 62 | 608260 | 39.32% | 39.52% | -0.20 | Review discounts and supplier costs. |
| BI_TB | 1 | Touring-1000 Blue- 46 | 283696 | 37.84% | 37.84% | 0.00 | Check stock availability before testing a promotion. |
| BI_TB | 2 | Touring-1000 Yellow- 46 | 271776 | 37.84% | 37.84% | 0.00 | Check stock availability before testing a promotion. |
| BI_TB | 3 | Touring-1000 Blue- 54 | 255088 | 37.84% | 37.84% | 0.00 | Check stock availability before testing a promotion. |
| CL_CA | 1 | AWC Logo Cap | 19710 | 31.24% | N/A | N/A | No eligible peer. Compare with prior periods. |
| CL_GL | 1 | Half-Finger Gloves- M | 11976 | 60.87% | 60.77% | 0.10 | Check stock availability before testing a promotion. |
| CL_GL | 2 | Half-Finger Gloves- S | 11688 | 60.66% | 60.88% | -0.22 | Review discounts and supplier costs. |
| CL_GL | 3 | Half-Finger Gloves- L | 10632 | 60.89% | 60.77% | 0.12 | Check stock availability before testing a promotion. |
| CL_JE | 1 | Long-Sleeve Logo Jersey- L | 22650 | 31.59% | 27.13% | 4.46 | Check stock availability before testing a promotion. |
| CL_JE | 2 | Long-Sleeve Logo Jersey- M | 22100 | 30.84% | 27.29% | 3.55 | Check stock availability before testing a promotion. |
| CL_JE | 3 | Long-Sleeve Logo Jersey- S | 21450 | 30.25% | 27.42% | 2.83 | Check stock availability before testing a promotion. |
| CL_SH | 1 | Women's Mountain Shorts- L | 14630 | 62.86% | 62.86% | 0.00 | Check stock availability before testing a promotion. |
| CL_SH | 2 | Women's Mountain Shorts- M | 13370 | 62.86% | 62.86% | 0.00 | Check stock availability before testing a promotion. |
| CL_SH | 3 | Women's Mountain Shorts- S | 12740 | 62.86% | 62.86% | 0.00 | Check stock availability before testing a promotion. |
| CL_SO | 1 | Racing Socks- M | 1476 | 66.67% | 66.67% | 0.00 | Check stock availability before testing a promotion. |
| CL_SO | 2 | Racing Socks- L | 1404 | 66.67% | 66.67% | 0.00 | Check stock availability before testing a promotion. |
| CL_VE | 1 | Classic Vest- L | 8192 | 62.50% | 62.50% | 0.00 | Check stock availability before testing a promotion. |
| CL_VE | 2 | Classic Vest- M | 8128 | 62.50% | 62.50% | 0.00 | Check stock availability before testing a promotion. |
| CL_VE | 3 | Classic Vest- S | 6656 | 62.50% | 62.50% | 0.00 | Check stock availability before testing a promotion. |

