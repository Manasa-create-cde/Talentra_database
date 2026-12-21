# Talentra Database Naming Standards

## 1. Table Names
- Use lowercase letters.
- Use snake_case.
- Use singular names.
- Example: `user_account`

## 2. Column Names
- Use lowercase snake_case.
- Example: `created_at`, `user_name`

## 3. Primary Keys
- Every table must have a primary key named `id`.
- Use a consistent ID data type across the database.

## 4. Foreign Keys
- Foreign key names must follow the referenced table name plus `_id`.
- Example: `user_id`
- Foreign keys must reference valid primary keys.

## 5. Data Types
- Use consistent data types for related columns.
- Use appropriate types for IDs, dates, timestamps, amounts, and text.

## 6. Constraints
- Define NOT NULL, UNIQUE, CHECK, and FOREIGN KEY constraints wherever required.
- Avoid duplicate records where uniqueness is required.

## 7. Audit Columns
- Include `created_at` and `updated_at` where applicable.
- Use appropriate timestamps for tracking record changes.

## 8. Relationships
- Define all table relationships clearly.
- Choose appropriate ON DELETE and ON UPDATE actions.

## 9. Security
- Never store plain-text passwords.
- Protect personal and sensitive information.
- Avoid storing sensitive data unnecessarily in logs.

## 10. Seed Data
- Seed data will be handled separately after schema creation and testing.
