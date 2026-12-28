# Project Requirements

## 1. Project Overview

The objective of this project is to develop an end-to-end
data warehouse using Microsoft SQL Server that consolidates
data from multiple business systems to support reporting,
analytics and data-driven decision-making.

## 2. Business Objectives

- Establish a centralized source of business data.
- Improve data quality and consistency.
- Enable customer behavior analysis.
- Evaluate product performance.
- Identify sales trends and growth opportunities.
- Support business intelligence and reporting.

## 3. Data Engineering Requirements

### Data Sources

The warehouse will integrate data from two source systems.

| Source System | Description | Format |
|---------------|-------------|--------|
| CRM | Customer, product and sales information | CSV |
| ERP | Customer demographics, locations and product categories | CSV |

### Data Quality

- Identify and remove duplicate records where appropriate.
- Handle missing and invalid values.
- Standardize inconsistent data formats.
- Validate relationships between datasets.
- Verify data integrity after transformation.

### Data Integration

- Combine CRM and ERP datasets into a unified data model.
- Establish consistent relationships between business entities.
- Prepare analytical datasets using dimensional modeling.

### Data Scope

- Focus on the latest available state of the source data.
- Preserve effective dates supplied for product versions. Match sales to versions using the order date.
- Keep sales without a unique valid version visible for reconciliation.

## 4. Data Warehouse Architecture

The project will follow the Medallion Architecture.

| Layer | Responsibility |
|-------|----------------|
| Bronze | Raw data ingestion |
| Silver | Data cleansing and transformation |
| Gold | Business-ready dimensional models |

## 5. Data Analytics Requirements

Develop SQL-based analytical reports to answer business
questions related to the following areas.

### Customer Analysis

- Who are the highest-value customers?
- How does customer purchasing behavior vary?
- Which geographical regions generate the most revenue?

### Product Analysis

- Which products generate the highest revenue?
- Which product categories perform best?
- Which products are underperforming?

### Sales Analysis

- How does revenue change over time?
- What is the monthly and yearly sales growth?
- What is the average order value?

## 6. Technology Stack

- Microsoft SQL Server
- SQL Server Management Studio (SSMS)
- T-SQL
- Draw.io
- Git and GitHub

## 7. Project Deliverables

- Data warehouse architecture diagram
- SQL database and schema creation scripts
- ETL pipelines
- Data quality validation scripts
- Dimensional data model
- Data catalog
- Analytical SQL queries
- Business insights and recommendations

## 8. Acknowledgements

This project follows Data With Baraa's SQL Data Warehouse
tutorial. The analysis includes customer cohorts, historical product matching,
report reconciliation and a Markdown export.

Reference:
https://github.com/DataWithBaraa/sql-data-warehouse-project

## Source System Integration

The following diagram illustrates the relationships
between CRM and ERP source tables, identifying the
business keys and transformations required for
data integration.

![Source System Relationships](source_relationships.png)

## Author

Malhar Vala
