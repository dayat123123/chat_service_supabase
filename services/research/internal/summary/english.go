package summary

import (
	"fmt"
	"math"
	"strings"
	"time"

	"olt-social/research/internal/analysis"
)

const (
	badgeEN      = "Automatic summary"
	disclaimerEN = "Generated automatically from the issuer's financial statements (IDX XBRL) using fixed formulas, without AI. Not investment advice."
)

type english struct {
	writer
}

func BuildEnglish(meta Meta, m analysis.Metrics) Document {
	e := english{writer{meta: meta, m: &m}}
	doc := Document{
		Version:    DocumentVersion,
		Badge:      badgeEN,
		Title:      e.reportTitle(),
		Subtitle:   e.subtitle(),
		Headline:   e.docHeadline(),
		Disclaimer: disclaimerEN,
	}
	if lead := e.lead(); lead != "" {
		doc.Blocks = append(doc.Blocks, Block{Type: "paragraph", Text: lead})
	}
	if metrics := e.metrics(); len(metrics) > 0 {
		doc.Blocks = append(doc.Blocks, Block{Type: "metrics", Metrics: metrics})
	}
	if points := e.points(); len(points) > 0 {
		doc.Blocks = append(doc.Blocks, Block{Type: "list", Style: "numbered", Items: points})
	}
	if takeaway := e.takeaway(); takeaway != "" {
		doc.Blocks = append(doc.Blocks, Block{Type: "callout", Title: "Key takeaway", Text: takeaway})
	}
	return doc
}

func (e english) reportTitle() string {
	if e.meta.Period == "FY" {
		return fmt.Sprintf("%d Annual Financial Report", e.meta.PeriodEnd.Year())
	}
	return fmt.Sprintf("%s %d Financial Report", quarterCodeEN(e.meta.Period), e.meta.PeriodEnd.Year())
}

func (e english) subtitle() string {
	parts := []string{}
	if e.meta.EntityName != "" {
		parts = append(parts, e.meta.EntityName)
	}
	switch e.meta.Audit {
	case "audited":
		parts = append(parts, "Audited")
	case "unaudited":
		parts = append(parts, "Unaudited")
	}
	return strings.Join(parts, " · ")
}

func (e english) ytd() string {
	switch e.m.Months {
	case 3:
		return "Q1"
	case 12:
		return "the full year"
	}
	return fmt.Sprintf("%d months", e.m.Months)
}

func (e english) quarter() string {
	return quarterCodeEN(e.meta.Period)
}

func (e english) scope() string {
	if e.standalone() {
		return e.quarter()
	}
	return e.ytd()
}

func (e english) label(name string) string {
	return name + " (" + strings.TrimPrefix(e.scope(), "the ") + ")"
}

func (e english) profitScope() (*float64, *float64, string) {
	net := e.m.Flow(analysis.NetProfit)
	if net == nil {
		return nil, nil, ""
	}
	if e.standalone() && net.Quarter != nil {
		return net.Quarter, net.QuarterPrior, e.quarter()
	}
	return net.YTD, net.YTDPrior, e.ytd()
}

func (e english) docHeadline() string {
	v, prior, scope := e.profitScope()
	if v == nil {
		return e.headline()
	}
	word := profitWordEN(*v)
	switch {
	case prior == nil:
		return fmt.Sprintf("%s for %s %s", word, scope, moneyEN(math.Abs(*v), e.meta.Currency))
	case *v >= 0 && *prior > 0:
		p, _ := change(*v, *prior)
		return fmt.Sprintf("%s for %s %s YoY", word, scope, wordsEN(p))
	case *v >= 0 && *prior < 0:
		return fmt.Sprintf("%s for %s, reversing a loss", word, scope)
	case *v < 0 && *prior > 0:
		return fmt.Sprintf("%s for %s, reversing a profit", word, scope)
	case *v < 0 && *prior < 0 && -*v < -*prior:
		return fmt.Sprintf("%s for %s narrows", word, scope)
	case *v < 0 && *prior < 0:
		return fmt.Sprintf("%s for %s widens", word, scope)
	}
	return fmt.Sprintf("%s for %s %s", word, scope, moneyEN(math.Abs(*v), e.meta.Currency))
}

func (e english) headline() string {
	title := e.reportTitle()
	switch e.meta.Audit {
	case "audited":
		title += " (audited)"
	case "unaudited":
		title += " (unaudited)"
	}
	return "$" + e.meta.EntityCode + " — " + title
}

func (e english) lead() string {
	v, prior, scope := e.profitScope()
	if v == nil {
		return ""
	}
	who := e.meta.EntityCode
	if e.meta.EntityName != "" {
		who += " (" + e.meta.EntityName + ")"
	}
	s := fmt.Sprintf("%s reported %s.", who, lowerFirst(profitPhraseEN(scope, *v, prior, e.meta.Currency, "of ")))
	if e.standalone() {
		net := e.m.Flow(analysis.NetProfit)
		s += fmt.Sprintf(" %s for %s reached %s%s.", profitWordEN(*net.YTD), e.ytd(),
			moneyEN(math.Abs(*net.YTD), e.meta.Currency), parenEN(net.YTD, net.YTDPrior))
	}
	return s
}

func (e english) metrics() []Metric {
	cur := e.meta.Currency
	var out []Metric
	addFlow := func(name, key string) {
		f := e.m.Flow(key)
		if f == nil {
			return
		}
		v, p := e.flowScope(f)
		out = append(out, Metric{Label: e.label(name), Value: moneyEN(*v, cur), Change: changeTextEN(v, p, "YoY"),
			Trend: trend(v, p)})
	}
	addBalance := func(label, key string) {
		b := e.m.Balance(key)
		if b == nil {
			return
		}
		base, suffix := b.YearAgo, "YoY"
		if e.m.BalanceBase != analysis.BaseYearAgo || base == nil {
			base, suffix = b.YearEnd, "YTD"
		}
		out = append(out, Metric{Label: label, Value: moneyEN(*b.End, cur), Change: changeTextEN(b.End, base, suffix),
			Trend: trend(b.End, base)})
	}
	addFlow("Net profit", analysis.NetProfit)
	switch e.m.Template {
	case "bank":
		addFlow("Net interest income", analysis.NetInterestIncome)
		addBalance("Loans", analysis.Loans)
	case "general":
		addFlow("Revenue", analysis.Revenue)
		addBalance("Total assets", analysis.Assets)
	default:
		addBalance("Total assets", analysis.Assets)
	}
	if r := e.m.Ratio(analysis.ROE); r != nil {
		metric := Metric{Label: e.roeLabel(), Value: percentEN(*r.Value)}
		if r.YearAgo != nil {
			metric.Change = "a year ago " + percentEN(*r.YearAgo)
			metric.Trend = trend(r.Value, r.YearAgo)
		}
		out = append(out, metric)
	}
	if len(out) > maxMetrics {
		out = out[:maxMetrics]
	}
	return out
}

func (e english) roeLabel() string {
	if e.m.Months == 12 {
		return "ROE"
	}
	return "Annualised ROE"
}

func (e english) points() []string {
	var out []string
	for _, part := range []string{e.income(), e.balance(), e.ratios()} {
		out = append(out, splitSentences(part)...)
	}
	if eps := e.m.Flow(analysis.EPS); eps != nil && eps.YTD != nil {
		s := fmt.Sprintf("EPS for %s %s", e.ytd(), perShareEN(*eps.YTD, e.meta.Currency))
		if eps.YTDPrior != nil {
			s += fmt.Sprintf(" (a year ago %s)", perShareEN(*eps.YTDPrior, e.meta.Currency))
		}
		out = append(out, s+".")
	}
	if len(out) > maxPoints {
		out = out[:maxPoints]
	}
	return out
}

func (e english) income() string {
	cur := e.meta.Currency
	var sentences []string
	switch e.m.Template {
	case "bank":
		if f := e.m.Flow(analysis.NetInterestIncome); f != nil {
			v, p := e.flowScope(f)
			sentences = append(sentences, fmt.Sprintf("Net interest income for %s %s%s.", e.scope(), moneyEN(*v, cur), parenEN(v, p)))
		}
		if f := e.m.Flow(analysis.Provision); f != nil {
			v, p := e.flowScope(f)
			if *v >= 0 {
				sentences = append(sentences, fmt.Sprintf("Loan-loss provisions for %s %s%s.", e.scope(), moneyEN(*v, cur), parenEN(v, p)))
			} else {
				sentences = append(sentences, fmt.Sprintf("Loan-loss provision reversals for %s %s.", e.scope(), moneyEN(-*v, cur)))
			}
		}
	case "general":
		if f := e.m.Flow(analysis.Revenue); f != nil {
			v, p := e.flowScope(f)
			sentences = append(sentences, fmt.Sprintf("Revenue for %s %s%s.", e.scope(), moneyEN(*v, cur), parenEN(v, p)))
		}
		var margins []string
		if r := e.m.Ratio(analysis.GrossMargin); r != nil {
			margins = append(margins, "gross margin "+percentEN(*r.Value))
		}
		if r := e.m.Ratio(analysis.NetMargin); r != nil {
			margins = append(margins, "net margin "+percentEN(*r.Value))
		}
		if len(margins) > 0 {
			sentences = append(sentences, capitalize(fmt.Sprintf("%s for %s.", strings.Join(margins, ", "), e.ytd())))
		}
		if f := e.m.Flow(analysis.OperatingCashFlow); f != nil {
			s := fmt.Sprintf("Operating cash flow for %s %s", e.ytd(), moneyEN(*f.YTD, cur))
			if net := e.m.Flow(analysis.NetProfit); net != nil && *net.YTD > 0 && *f.YTD > 0 {
				s += fmt.Sprintf(" (%s net profit)", timesEN(*f.YTD / *net.YTD))
			}
			sentences = append(sentences, s+".")
		}
	}
	return strings.Join(sentences, " ")
}

func (e english) balance() string {
	cur := e.meta.Currency
	var sentences []string
	item := func(label, key string) string {
		b := e.m.Balance(key)
		if b == nil {
			return ""
		}
		return label + " " + moneyEN(*b.End, cur) + e.balanceChange(b)
	}
	switch e.m.Template {
	case "bank":
		if s := item("Loans", analysis.Loans); s != "" {
			sentences = append(sentences, s+".")
		}
		if s := item("Customer deposits", analysis.Deposits); s != "" {
			if r := e.m.Ratio(analysis.CASARatio); r != nil {
				s += ", CASA " + percentEN(*r.Value)
			}
			sentences = append(sentences, s+".")
		}
	default:
		var items []string
		for _, it := range []struct{ label, key string }{{"Total assets", analysis.Assets}, {"equity", analysis.EquityParent}} {
			if s := item(it.label, it.key); s != "" {
				items = append(items, s)
			}
		}
		if len(items) > 0 {
			sentences = append(sentences, capitalize(strings.Join(items, ", "))+".")
		}
		var levers []string
		if r := e.m.Ratio(analysis.DER); r != nil {
			levers = append(levers, "debt-to-equity "+timesEN(*r.Value))
		}
		if r := e.m.Ratio(analysis.CurrentRatio); r != nil {
			levers = append(levers, "current ratio "+timesEN(*r.Value))
		}
		if len(levers) > 0 {
			sentences = append(sentences, capitalize(strings.Join(levers, ", "))+".")
		}
	}
	return strings.Join(sentences, " ")
}

func (e english) balanceChange(b *analysis.Balance) string {
	var parts []string
	switch {
	case e.m.BalanceBase == analysis.BaseYearAgo && b.YearAgo != nil:
		if p, ok := change(*b.End, *b.YearAgo); ok {
			parts = append(parts, signedEN(p)+" YoY")
		}
	case b.YearEnd != nil:
		if p, ok := change(*b.End, *b.YearEnd); ok {
			parts = append(parts, signedEN(p)+" since "+e.yearEndLabel())
		}
	}
	if b.Previous != nil {
		if p, ok := change(*b.End, *b.Previous); ok {
			parts = append(parts, signedEN(p)+" QoQ")
		}
	}
	if len(parts) == 0 {
		return ""
	}
	return " (" + strings.Join(parts, ", ") + ")"
}

func (e english) yearEndLabel() string {
	if e.meta.PeriodStart.Month() == time.January && e.meta.PeriodStart.Day() == 1 {
		return fmt.Sprintf("end-%d", e.meta.PeriodStart.Year()-1)
	}
	return "the previous financial year-end"
}

func (e english) ratios() string {
	var sentences []string
	if r := e.m.Ratio(analysis.ROE); r != nil {
		s := e.roeLabel() + " " + percentEN(*r.Value)
		if r.YearAgo != nil {
			s += " (a year ago " + percentEN(*r.YearAgo) + ")"
		}
		sentences = append(sentences, s+".")
	}
	if r := e.m.Ratio(analysis.CostToIncome); r != nil {
		sentences = append(sentences, "Cost-to-income ratio "+percentEN(*r.Value)+".")
	}
	return strings.Join(sentences, " ")
}

func (e english) takeaway() string {
	var notes []string
	v, prior, scope := e.profitScope()
	if v != nil && prior != nil && (*v >= 0) != (*prior >= 0) && *prior != 0 {
		if *v >= 0 {
			notes = append(notes, fmt.Sprintf("Results for %s swung from a loss to a profit.", scope))
		} else {
			notes = append(notes, fmt.Sprintf("Results for %s swung from a profit to a loss.", scope))
		}
	}
	if net := e.m.Flow(analysis.NetProfit); e.standalone() && net != nil && net.Quarter != nil && net.EarlierAvg != nil &&
		*net.Quarter > 0 && *net.EarlierAvg > 0 {
		rel := "above"
		if *net.Quarter < *net.EarlierAvg {
			rel = "below"
		}
		notes = append(notes, fmt.Sprintf("%s profit was %s the average of earlier quarters this year.", e.quarter(), rel))
	}
	switch e.m.Template {
	case "bank":
		if f := e.m.Flow(analysis.Provision); f != nil {
			cur, pri := e.flowScope(f)
			if p, ok := changeOf(cur, pri); ok && math.Abs(p) >= 20 {
				effect := "supporting profit"
				if p > 0 {
					effect = "weighing on profit"
				}
				notes = append(notes, fmt.Sprintf("Loan-loss provisions %s YoY, %s.", wordsEN(p), effect))
			}
		}
		loans, nii := e.m.Balance(analysis.Loans), e.m.Flow(analysis.NetInterestIncome)
		if loans != nil && nii != nil && e.m.BalanceBase == analysis.BaseYearAgo {
			cur, pri := e.flowScope(nii)
			lg, okL := changeOf(loans.End, loans.YearAgo)
			ng, okN := changeOf(cur, pri)
			if okL && okN && lg-ng >= 5 {
				notes = append(notes, fmt.Sprintf("Loans grew %s YoY, faster than net interest income (%s).",
					numberEN(lg, 1)+"%", signedEN(ng)))
			}
		}
	case "general":
		rev, gp := e.m.Flow(analysis.Revenue), e.m.Flow(analysis.GrossProfit)
		if rev != nil && v != nil {
			rv, rp := e.flowScope(rev)
			pg, okP := changeOf(v, prior)
			rg, okR := changeOf(rv, rp)
			if okP && okR && math.Abs(pg) >= 1 && math.Abs(rg) >= 1 && (pg > 0) != (rg > 0) {
				notes = append(notes, fmt.Sprintf("%s for %s was %s even though revenue was %s.", profitWordEN(*v), scope,
					wordsEN(pg), wordsEN(rg)))
			}
		}
		if rev != nil && gp != nil && rev.YTD != nil && rev.YTDPrior != nil && gp.YTD != nil && gp.YTDPrior != nil &&
			*rev.YTD > 0 && *rev.YTDPrior > 0 {
			now, before := *gp.YTD / *rev.YTD, *gp.YTDPrior / *rev.YTDPrior
			if math.Abs(now-before) >= 0.01 {
				dir := "widened"
				if now < before {
					dir = "narrowed"
				}
				notes = append(notes, fmt.Sprintf("Gross margin %s from %s to %s.", dir, percentEN(before), percentEN(now)))
			}
		}
	}
	if len(notes) == 0 && v != nil {
		return fmt.Sprintf("Results for %s were broadly in line with the same period last year.", scope)
	}
	if len(notes) > 2 {
		notes = notes[:2]
	}
	return strings.Join(notes, " ")
}

func profitPhraseEN(scope string, v float64, prior *float64, currency, link string) string {
	head := fmt.Sprintf("%s for %s %s%s", profitWordEN(v), scope, link, moneyEN(math.Abs(v), currency))
	if prior == nil {
		return head
	}
	switch {
	case v >= 0 && *prior > 0:
		p, _ := change(v, *prior)
		return head + ", " + wordsEN(p) + " YoY"
	case v >= 0 && *prior < 0:
		return head + ", reversing a loss of " + moneyEN(-*prior, currency) + " a year earlier"
	case v < 0 && *prior < 0:
		trend := "wider"
		if -v < -*prior {
			trend = "narrower"
		}
		return head + ", " + trend + " than the loss of " + moneyEN(-*prior, currency) + " a year earlier"
	case v < 0 && *prior > 0:
		return head + ", reversing a profit of " + moneyEN(*prior, currency) + " a year earlier"
	}
	return head
}

func profitWordEN(v float64) string {
	if v < 0 {
		return "Net loss"
	}
	return "Net profit"
}

func parenEN(v, prior *float64) string {
	if v == nil || prior == nil {
		return ""
	}
	if p, ok := change(*v, *prior); ok {
		return " (" + signedEN(p) + " YoY)"
	}
	return ""
}

func changeTextEN(cur, prior *float64, suffix string) string {
	if p, ok := changeOf(cur, prior); ok {
		return signedEN(p) + " " + suffix
	}
	return ""
}

func quarterCodeEN(period string) string {
	switch period {
	case "Q1", "Q2", "Q3":
		return period
	}
	return "Q4"
}

func numberEN(v float64, decimals int) string {
	return formatNumber(v, decimals, ',', '.')
}

func moneyEN(v float64, currency string) string {
	a := math.Abs(v)
	sign := ""
	if v < 0 {
		sign = "-"
	}
	if currency == "IDR" {
		switch {
		case a >= 1e12:
			return sign + "Rp" + numberEN(a/1e12, 2) + " trillion"
		case a >= 1e9:
			return sign + "Rp" + numberEN(a/1e9, 2) + " billion"
		case a >= 1e6:
			return sign + "Rp" + numberEN(a/1e6, 1) + " million"
		}
		return sign + "Rp" + numberEN(a, 0)
	}
	symbol := currency + " "
	if currency == "USD" {
		symbol = "US$"
	}
	switch {
	case a >= 1e9:
		return sign + symbol + numberEN(a/1e9, 2) + " billion"
	case a >= 1e6:
		return sign + symbol + numberEN(a/1e6, 2) + " million"
	case a >= 1e3:
		return sign + symbol + numberEN(a/1e3, 1) + " thousand"
	}
	return sign + symbol + numberEN(a, 0)
}

func perShareEN(v float64, currency string) string {
	decimals := 4
	switch a := math.Abs(v); {
	case a >= 100:
		decimals = 0
	case a >= 1:
		decimals = 2
	}
	text := numberEN(math.Abs(v), decimals)
	if strings.Contains(text, ".") {
		text = strings.TrimRight(strings.TrimRight(text, "0"), ".")
	}
	sign := ""
	if v < 0 && strings.Trim(text, "0.") != "" {
		sign = "-"
	}
	switch currency {
	case "IDR":
		return sign + "Rp" + text
	case "USD":
		return sign + "US$" + text
	}
	return sign + currency + " " + text
}

func signedEN(p float64) string {
	if math.Abs(p) < 0.05 {
		return "0.0%"
	}
	if p > 0 {
		return "+" + numberEN(p, 1) + "%"
	}
	return numberEN(p, 1) + "%"
}

func wordsEN(p float64) string {
	switch {
	case math.Abs(p) < 0.05:
		return "flat"
	case p > 0:
		return "up " + numberEN(p, 1) + "%"
	}
	return "down " + numberEN(-p, 1) + "%"
}

func percentEN(v float64) string {
	return numberEN(v*100, 1) + "%"
}

func timesEN(v float64) string {
	return numberEN(v, 2) + "x"
}
