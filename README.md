# ZARONIA OIS Curve Bootstrapper

A Julia implementation that bootstraps a **ZARONIA overnight index swap (OIS) curve** from par swap quotes. It produces discount factors, zero (spot) rates and forward rates, reprices the input quotes as a check, and plots the resulting curves.

ZARONIA (the South African Rand Overnight Index Average) is the risk-free rate replacing JIBAR in South African markets, so a ZARONIA OIS curve is the building block for discounting and for projecting rates in the post-JIBAR world.

## Features

- Reads market quotes, year fractions and accruals from an Excel workbook
- Bootstraps discount factors pillar by pillar
- Handles pillars with no market quote by interpolating zero rates between quoted (anchor) pillars, solving for the unknown rate with Newton-Raphson
- Converts discount factors to continuously compounded zero rates and to forward rates
- Reprices the input quotes from the curve and reports the error in basis points
- Plots the zero curve, discount curve, forward curve, and quoted vs repriced rates

## Requirements

- Julia 1.6 or later (tested version: Julia 1.10)
- Packages: `DataFrames`, `CSV`, `XLSX`, `Plots`, `Printf` (standard library)

```julia
using Pkg
Pkg.add(["DataFrames", "CSV", "XLSX", "Plots"])
```

## Input data

Place a workbook named `Data.xlsx` in the same folder as the script, with three sheets:

| Sheet | Column | Contents |
|---|---|---|
| `ZARONIA Quotes` | `MTM` | Par swap quotes as decimals (e.g. `0.0725` for 7.25%). Use `0.0` for a pillar with no quote |
| `Year Fracs` | `Year Fracs` | Time to each pillar in years |
| `Accruals` | `Accrual` | Accrual period for each pillar |

All three columns must have the same length, one row per pillar, ordered by maturity.

## Usage

```julia
include("Bootstrap_code.jl")
```

Running the script prints four tables (discount factors, zero rates, repriced quotes with errors, forward rates) and displays four plots.

To read a different file, change the call near the bottom of the script:

```julia
excel_data = read_data("Data", "xlsx")
```

`read_data` also supports `"csv"` for single-table files, but the main script expects the multi-sheet Excel layout above.

## Method

Notation: `r_i` is the par quote, `a_i` the accrual period, `t_i` the time in years, and `DF_i` the discount factor at pillar `i`.

**1. Short end (first 7 pillars).** These are treated as single-payment instruments:

```
DF_i = 1 / (1 + r_i * a_i)
```

**2. Longer pillars with a quote at the previous pillar.** Solving the par swap condition for the new discount factor:

```
DF_k = (1 - r_k * SUM[j = 7 to k-1] DF_j * a_j) / (1 + r_k * a_k)
```

**3. Longer pillars with unquoted pillars in between.** Let `p` be the previous anchor pillar (the last one with a quote). Zero rates for the unquoted pillars `j` between `p` and `k` are linearly interpolated between the zero rate at `p` and an unknown zero rate `z` at `k`. The par condition then becomes a single equation in `z`:

```
f(z) = r_k * ( SUM[j = 7 to p] DF_j * a_j
             + SUM[j = p+1 to k-1] exp(-z_j(z) * t_j) * a_j
             + exp(-z * t_k) * a_k )
       + exp(-z * t_k) - 1 = 0

where z_j(z) is the linearly interpolated zero rate at pillar j
```

This is solved with Newton-Raphson (analytic derivative, tolerance `1e-10`, at most 100 iterations, starting from the previous anchor's zero rate). The solved rate then fills in the discount factors for every pillar in the gap.

**4. Outputs.**

```
Zero rate:       z_i = -ln(DF_i) / t_i

Forward rate:    first 7 pillars:  (1 / t_i) * (1 / DF_i - 1)
                 afterwards:       (1 / (t_i - t_(i-1))) * (DF_(i-1) / DF_i - 1)

Repriced quote:  short end:  (1 - DF_i) / (DF_i * a_i)
                 swaps:      (1 - DF_i) / SUM[j = 7 to i] DF_j * a_j

Error (bps):     (repriced - market) * 10000
```

## Functions

| Function | Purpose |
|---|---|
| `read_data` | Loads a CSV or Excel file |
| `anchor_points` | Finds the previous pillar that has a market quote |
| `interpolation` | Linear interpolation of rates between two pillars |
| `newton_raph` | Newton-Raphson root finder |
| `discount_factors` | Bootstraps the discount curve |
| `zero_rates` | Converts discount factors to zero rates |
| `forward_rates` | Derives forward rates from discount factors |
| `reprice` | Reprices market quotes and returns the error in bps |

## Assumptions and limitations

- The split between single-payment and swap pillars is hard-coded at 7 pillars. If your quote set is laid out differently, update the index `7` in `discount_factors`, `forward_rates` and `reprice`.
- A quote of `0.0` is treated as "no quote". A genuine 0% quote would be skipped.
- Repricing errors are only meaningful for quoted pillars. Unquoted pillars have a market quote of `0.0`, so their error entries reflect that placeholder, not a real mismatch. The quote comparison plot filters to quoted pillars only.
- Interpolation between anchors is linear in continuously compounded zero rates.
- Plot axis limits (0 to 35 years, zero rates up to 10%) are fixed in the script and may need adjusting for other data.

## Project structure

```
.
├── Bootstrap_code.jl   # Bootstrapping, repricing and plotting
├── Data.xlsx           # Market quotes, year fractions, accruals (not included)
```

## Author

Simane Lusani
