# Talentra Database Design

PostgreSQL database design for Talentra, a job search platform. Built for the Talentra Database Design Hackathon (Northbridge Workforce Systems).

## Status

The database is being rebuilt. The data dictionary is a draft: data types, keys, references, rules and descriptions were inferred from table and column names and still need checking.

## Contents

| File | What it holds |
|---|---|
| `Talentra_Data_Dictionary.xlsx` | 141 tables, 1,596 columns, one row per column |

## Schemas

| Schema | Tables |
|---|---|
| master | 16 |
| profile | 21 |
| jobs | 15 |
| administration | 15 |
| organisation | 9 |
| gig | 11 |
| licensing | 6 |
| sourcing | 4 |
| billing | 13 |
| notification | 15 |
| analytics | 16 |

## Naming rules

- Names are lowercase with underscores.
- Each table's primary key is `id`.
- Foreign keys usually end in `_id`, for example `country_id`.

## Tools

PostgreSQL 17 and pgAdmin.
