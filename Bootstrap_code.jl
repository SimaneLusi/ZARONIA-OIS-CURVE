using DataFrames
using CSV
using XLSX
using Plots
using Printf

# Extracts data from excel and CSV files
function read_data(file_name, file_type)
    if file_type == "csv"
        data = CSV.read("$(file_name).csv",DataFrame)
    elseif file_type == "xlsx"
        data = XLSX.readxlsx("$(file_name).xlsx")
    else
        println("The file type can either be xlsx or csv, enter one of those")
        return nothing
    end
    return data
end

# Function to check for the anchor points
function anchor_points(market_quotes,i)
    prev = findlast(!=(0.0), market_quotes[1:i-1])
    return prev
end

# interpolation function
function interpolation(t,ti,ti_1,ri,ri_1)
    return (((t - ti) / (ti_1 - ti)) *ri_1 + ((ti_1 - t) / (ti_1 - ti)) * ri)
end

# Root-finding fuction
function newton_raph(f, fp,  p0,  tol, Max_iter=100)
    i = 1
    while i  <= Max_iter
        p = p0 - f(p0)/fp(p0)

        if abs(p-p0) < tol && abs(f(p)) < tol
            return p
        end
        i = i + 1
        p0 = p 
    end
    error("The method failed after $Max_iter iterations")
end

# bootstrapping function
function discount_factors(rates,Accrual,Tenor)

    n = length(Accrual)
    DF = zeros(n)
    
    for i in 1:7 
        DF[i] = (1) / (1 + (rates[i] * Accrual[i]))
    end

    for k in 8:n
        
        if rates[k] == 0.0
            continue
        end

        previous_anchor_point = anchor_points(rates,k)

        if previous_anchor_point == k - 1
            DF[k] = (1- rates[k] * sum(DF[7:k-1] .* Accrual[7:k-1]))/(1 + rates[k] *Accrual[k])
        else
            gap = (previous_anchor_point + 1) : (k - 1)

            total_sum = sum(DF[7:previous_anchor_point] .* Accrual[7:previous_anchor_point])
            previous_spot_rate = - (1/Tenor[previous_anchor_point]) * log(DF[previous_anchor_point])

            df(j,x) = interpolation(Tenor[j],Tenor[previous_anchor_point],Tenor[k],previous_spot_rate,x)
            P(j) = (Tenor[j] - Tenor[previous_anchor_point])/(Tenor[k] - Tenor[previous_anchor_point])

            f(x) = rates[k] * (total_sum + sum(exp(-df(j,x) * Tenor[j]) * Accrual[j] for j in gap) + exp(-x * Tenor[k]) * Accrual[k]) + exp(-x * Tenor[k]) - 1
            f_p(x) = - rates[k] * (sum(exp(-df(j,x) * Tenor[j]) * Accrual[j] * Tenor[j] * P(j) for j in gap) + exp(-x * Tenor[k]) * Accrual[k] * Tenor[k]) - exp(-x * Tenor[k]) * Tenor[k]

            z_r = newton_raph(f,f_p,previous_spot_rate,1e-10)

            for j in gap
                DF[j] = exp(-df(j,z_r)*Tenor[j])
            end
            DF[k] = exp(-z_r*Tenor[k])
        end
    end
    return DF
end

# forward curve fuction
function forward_rates(tenor,disc_factors)
    n = length(disc_factors)
    forward_rate = zeros(n)

    for i in 1:7
        forward_rate[i] = (1/tenor[i]) * ((1/disc_factors[i]) - 1)
    end

    for i in 8:n
        forward_rate[i] = (1/(tenor[i] - tenor[i-1])) * ((disc_factors[i-1]/disc_factors[i]) - 1)
    end
    forward_rate
end

# Function to converts discount factors to spot rates (zero rates)
function zero_rates(discount_Factors, Tenors)
    n = length(discount_Factors)
    zero_rates = zeros(n)

    for i in 1:n
        zero_rates[i] = (-1 / (Tenors[i])) * log(discount_Factors[i])
    end
    return zero_rates
end

# Function to reprice the market quotes using bo
function reprice(Disc_F,market_quote,Tenor)
    n = length(Disc_F)
    implied_rates = zeros(n)
    err = zeros(n)

    for k in 1:7
        implied_rates[k] = (1 - Disc_F[k]) / (Disc_F[k] * Tenor[k])
    end

    for i in 8:n
        annuity = sum(Disc_F[7:i] .* Tenor[7:i])
        implied_rates[i] = (1 - Disc_F[i]) / annuity
    end
    for j in 1:n 
        err[j] = (implied_rates[j] - market_quote[j])*10000
    end
    return implied_rates,err
end

excel_data = read_data("Data", "xlsx") # Extracts the file named Data

swap_rates = DataFrame(XLSX.gettable(excel_data["ZARONIA Quotes"])) # Extracts a sheet named "ZARONIA Quotes" from the file. 
year_fracs = DataFrame(XLSX.gettable(excel_data["Year Fracs"])) # Extracts a sheet named "Year Fracs" from the file. 
Acc_rual = DataFrame(XLSX.gettable(excel_data["Accruals"])) # Extracts a sheet named "Accruals" from the file.  

par_r = swap_rates[!,"MTM"] # Market quotes from the market.
yFracs = year_fracs[!,"Year Fracs"] # Year fractions from excel.
accrual = Acc_rual[!,"Accrual"] # Accruals determined from excel.

discount_factor = discount_factors(par_r,accrual,yFracs) # Derives discount factors from the bootstrapping function.

zero_Rates = zero_rates(discount_factor,yFracs) # converts the discount factors to zero rates.

repricing, err_or = reprice(discount_factor,par_r,accrual) # Reprices the observed market quotes and the error.

forwards = forward_rates(yFracs,discount_factor) # Extracts forward rates

disc_f = DataFrame(
    Tenor = yFracs,
    DiscountFactor = discount_factor,
)
println(disc_f) # display discount factors as a data frame.

zeroR = DataFrame(
    Tenor = yFracs,
    Zero_Rates = zero_Rates
)
println(zeroR) # display zero rates as a data frame.

re_price = DataFrame(
    Market_Quotes = par_r,
    Repriced_quotes = repricing, 
    Error = err_or
)
println(re_price) # display observed market quotes, repriced quotes, and error as a data frame.

fwrds = DataFrame(
    Time = yFracs,
    Forwards_rates = forwards
)
println(fwrds) # display forward rates.

p = plot(
    yFracs,
    zero_Rates,
    seriestype = :scatter,
    markershape = :circle,
    markersize = 4,
    markercolor = :lightblue,
    markerstrokewidth = 0,
    label = "",
    xlabel = "Time",
    ylabel = "Zero Rates",
    title = "OIS Curve",
    xlims = (0,35),
    ylims = (0,0.1),
    xticks = 0:5:35,
    yticks = 0:0.01:0.1,
    xformatter = x -> @sprintf("%.2f", x),
    grid = true,
    gridalpha = 0.25,
    background_color = RGB(0.25, 0.25, 0.25),
    size = (800,480)
) # Plots the OIS term structure.
display(p)

P1 = plot(
    yFracs,
    discount_factor,
    seriestype = :line,
    linewidth = 2,
    label = "",
    xlabel = "Time",
    ylabel = "Discount Factors",
    title = "ZARONIA DISCOUNT CURVE",
    xlims = (0, 35),
    ylims = (0, 1.2),
    xticks = 0:5:35,
    yticks = 0:0.2:1.2,
    grid = true,
    background_color = RGB(0.25, 0.25, 0.25),
    size = (800, 480),
) # Plots the OIS discount curve.
display(P1)

# Only the pillars that have a market quote
q = par_r .!= 0.0

p2 = plot(
    yFracs[q],
    par_r[q] .* 100,
    color = :blue,
    linewidth = 1.5,
    marker = :circle,
    markersize = 5,
    markercolor = :blue,
    label = "Market Quote (MtM Quote in %)",
    xlabel = "Time (years)",
    ylabel = "Quote (%)",
    title = "ZARONIA Quotes vs Repriced Quotes",
    legend = :topleft,
    grid = true,
    gridalpha = 0.25,
    framestyle = :box,
) # market quotes

plot!(
    p2,
    yFracs[q],
    repricing[q] .* 100,
    color = :red,
    linestyle = :dash,
    marker = :circle,
    markersize = 3,
    markercolor = :red,
    label = "Repriced Quote (converted to %)",
) # repriced quotes

p4 = plot(p2, layout = (2, 1), size = (800, 800))
display(p4)

plot(
    yFracs,
    forwards,
    xlabel = "Time",
    ylabel = "Forward Rate",
    title = "ZARONIA OIS Forward Curve",
    grid = true,
    background_color = RGB(0.25, 0.25, 0.25),
    size = (800,480)
) # Plots the OIS forward curves