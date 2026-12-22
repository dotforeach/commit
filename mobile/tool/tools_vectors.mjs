import fs from 'node:fs';
const d = '/home/neox/Documents/freelance/atheneox/dotforeach/commit/frontend/src/app/features/tools/';
const m = await import(d + 'tools-math.ts');
const t = await import(d + 'tax-math.ts');
const out = {
  compound: [{ initial: 1000, monthly: 100, annualRate: 0.06, years: 20 }, { initial: 0, monthly: 250.5, annualRate: 0.045, years: 7.5 }].map((i) => ({ i, o: m.compoundGrowth(i) })),
  mortgage: [{ price: 150000, downPayment: 15000, annualRate: 0.0623, years: 30, subsidyPoints: 0, subsidyYears: 7 }, { price: 180000, downPayment: 20000, annualRate: 0.07, years: 25, subsidyPoints: 0.02, subsidyYears: 7 }].map((i) => ({ i, o: m.mortgage(i) })),
  card: [{ balance: 2000, annualRate: 0.1899, fixedPayment: null, minimumPct: 0.03, minimumFloor: 25 }, { balance: 2000, annualRate: 0.1899, fixedPayment: 200, minimumPct: 0.03, minimumFloor: 25 }, { balance: 5000, annualRate: 0.3, fixedPayment: 50, minimumPct: 0.03, minimumFloor: 25 }].map((i) => ({ i, o: m.cardPayoff(i) })),
  debit: [{ annualFees: 0, otherAtmPerMonth: 2, otherAtmFee: 1.5, extraTellerPerMonth: 0, tellerFee: 2, annualRate: 0.005, averageBalance: 1000 }].map((i) => ({ i, o: m.debitAnnualCost({ name: 'x', ...i }) })),
  vs: [{ amount: 600, cashbackPct: 0.01, annualRate: 0.1899, months: 6 }].map((i) => ({ i, o: m.debitVsCredit(i) })),
  salary: [500, 1000, 1234.56, 4000, 5000, 9999.99].map((g) => ({ g, o: t.salaryBreakdown(g), b: t.toPeriod(t.salaryBreakdown(g), 'biweekly') })),
  table: [{ from: 600, to: 2000, step: 100 }, { from: 0, to: 100000, step: 10 }].map((i) => ({ i, o: t.salaryTable(i.from, i.to, i.step) })),
};
fs.writeFileSync('../tools_vectors.json', JSON.stringify(out));
console.log('ok');
