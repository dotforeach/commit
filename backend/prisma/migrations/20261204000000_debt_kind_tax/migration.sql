-- Deudas con el gobierno (impuestos, tasas, multas): críticas por defecto en el Plan mágico.
ALTER TYPE "DebtKind" ADD VALUE 'TAX' AFTER 'CAR_LOAN';
