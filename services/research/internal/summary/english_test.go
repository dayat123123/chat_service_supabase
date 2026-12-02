package summary

import (
	"encoding/json"
	"reflect"
	"strings"
	"testing"

	"olt-social/research/internal/analysis"
	"olt-social/research/internal/xbrltest"
)

func buildEN(t *testing.T, cur xbrltest.Spec, previous, priorYear *xbrltest.Spec) Document {
	t.Helper()
	r, snap := report(t, cur, "cur")
	in := analysis.Input{Current: *snap}
	if previous != nil {
		_, in.Previous = report(t, *previous, "prev")
	}
	if priorYear != nil {
		_, in.PriorYear = report(t, *priorYear, "py")
	}
	m := meta(r)
	m.EntityName = r.EntityName
	return BuildEnglish(m, analysis.Analyze(in).Metrics)
}

func TestBankDocumentEnglish(t *testing.T) {
	q2, py := xbrltest.BankQ2(), xbrltest.BankQ3PriorYear()
	doc := buildEN(t, xbrltest.BankQ3(), &q2, &py)
	if doc.Version != 1 || doc.Badge != "Automatic summary" || doc.Title != "Q3 2026 Financial Report" ||
		doc.Subtitle != "PT Bank Contoh Tbk. · Unaudited" || doc.Headline != "Net profit for Q3 up 18.2% YoY" ||
		doc.Disclaimer != "Generated automatically from the issuer's financial statements (IDX XBRL) using fixed formulas, "+
			"without AI. Not investment advice." {
		t.Fatalf("header = %+v", doc)
	}
	if got := types(doc); !reflect.DeepEqual(got, []string{"paragraph", "metrics", "list", "callout"}) {
		t.Fatalf("blocks = %v", got)
	}
	if doc.Blocks[0].Text != "ABCD (PT Bank Contoh Tbk.) reported net profit for Q3 of Rp13.00 trillion, up 18.2% YoY. "+
		"Net profit for 9 months reached Rp36.00 trillion (+12.5% YoY)." {
		t.Fatalf("lead = %q", doc.Blocks[0].Text)
	}
	want := []Metric{
		{Label: "Net profit (Q3)", Value: "Rp13.00 trillion", Change: "+18.2% YoY", Trend: "up"},
		{Label: "Net interest income (Q3)", Value: "Rp21.00 trillion", Change: "+7.7% YoY", Trend: "up"},
		{Label: "Loans", Value: "Rp900.00 trillion", Change: "+12.5% YoY", Trend: "up"},
		{Label: "Annualised ROE", Value: "19.6%", Change: "a year ago 19.0%", Trend: "up"},
	}
	if !reflect.DeepEqual(doc.Blocks[1].Metrics, want) {
		t.Fatalf("metrics = %+v", doc.Blocks[1].Metrics)
	}
	wantItems := []string{
		"Net interest income for Q3 Rp21.00 trillion (+7.7% YoY).",
		"Loan-loss provisions for Q3 Rp800.00 billion (-42.9% YoY).",
		"Loans Rp900.00 trillion (+12.5% YoY, +2.3% QoQ).",
		"Customer deposits Rp1,000.00 trillion (+5.3% YoY, +1.0% QoQ), CASA 90.0%.",
		"Annualised ROE 19.6% (a year ago 19.0%).",
	}
	if list := doc.Blocks[2]; list.Style != "numbered" || !reflect.DeepEqual(list.Items, wantItems) {
		t.Fatalf("list = %q", list.Items)
	}
	if c := doc.Blocks[3]; c.Title != "Key takeaway" || c.Text != "Q3 profit was above the average of earlier quarters "+
		"this year. Loan-loss provisions down 42.9% YoY, supporting profit." {
		t.Fatalf("callout = %+v", c)
	}
}

func TestBankDocumentEnglishWithoutComparatives(t *testing.T) {
	doc := buildEN(t, xbrltest.BankQ3(), nil, nil)
	if doc.Headline != "Net profit for 9 months up 12.5% YoY" {
		t.Fatalf("headline = %q", doc.Headline)
	}
	if m := doc.Blocks[1].Metrics[0]; m.Label != "Net profit (9 months)" || m.Value != "Rp36.00 trillion" {
		t.Fatalf("profit metric = %+v", m)
	}
	if m := doc.Blocks[1].Metrics[2]; m.Label != "Loans" || m.Change != "+5.9% YTD" {
		t.Fatalf("balance metric = %+v", m)
	}
	if !reflect.DeepEqual(doc.Blocks[2].Items[2], "Loans Rp900.00 trillion (+5.9% since end-2025).") {
		t.Fatalf("list = %q", doc.Blocks[2].Items)
	}
}

func TestGeneralDocumentEnglishTakeaway(t *testing.T) {
	doc := buildEN(t, xbrltest.General(), nil, nil)
	if doc.Title != "2025 Annual Financial Report" || doc.Subtitle != "PT Contoh Industri Tbk. · Audited" ||
		doc.Headline != "Net profit for the full year down 10.0% YoY" {
		t.Fatalf("header = %+v", doc)
	}
	if m := doc.Blocks[1].Metrics[0]; m.Label != "Net profit (full year)" || m.Value != "Rp4.50 trillion" {
		t.Fatalf("profit metric = %+v", m)
	}
	wantItems := []string{
		"Revenue for the full year Rp40.00 trillion (+11.1% YoY).",
		"Gross margin 30.0%, net margin 11.3% for the full year.",
		"Operating cash flow for the full year Rp6.00 trillion (1.33x net profit).",
		"Total assets Rp60.00 trillion (+9.1% YoY), equity Rp35.00 trillion (+9.4% YoY).",
		"Debt-to-equity 0.67x, current ratio 2.00x.",
	}
	if list := doc.Blocks[2]; !reflect.DeepEqual(list.Items, wantItems) {
		t.Fatalf("list = %q", list.Items)
	}
	if c := doc.Blocks[len(doc.Blocks)-1]; c.Text != "Net profit for the full year was down 10.0% even though revenue was up 11.1%." {
		t.Fatalf("callout = %q", c.Text)
	}
}

func TestLossDocumentEnglish(t *testing.T) {
	s := xbrltest.General()
	s.Current["ProfitLossAttributableToParentEntity"] = -2e12
	doc := buildEN(t, s, nil, nil)
	if doc.Headline != "Net loss for the full year, reversing a profit" {
		t.Fatalf("headline = %q", doc.Headline)
	}
	if !strings.HasPrefix(doc.Blocks[0].Text, "WXYZ (PT Contoh Industri Tbk.) reported net loss for the full year of Rp2.00 trillion, "+
		"reversing a profit of ") {
		t.Fatalf("lead = %q", doc.Blocks[0].Text)
	}
	if c := doc.Blocks[len(doc.Blocks)-1]; !strings.HasPrefix(c.Text, "Results for the full year swung from a profit to a loss.") {
		t.Fatalf("callout = %q", c.Text)
	}
}

func TestLossPhrasesEnglish(t *testing.T) {
	profit := func(v float64) *float64 { return &v }
	cases := []struct {
		cur   float64
		prior *float64
		want  string
	}{
		{5e12, profit(4e12), "Net profit for 9 months Rp5.00 trillion, up 25.0% YoY"},
		{5e12, profit(5e12), "Net profit for 9 months Rp5.00 trillion, flat YoY"},
		{5e12, profit(-2e12), "Net profit for 9 months Rp5.00 trillion, reversing a loss of Rp2.00 trillion a year earlier"},
		{-1e12, profit(-2e12), "Net loss for 9 months Rp1.00 trillion, narrower than the loss of Rp2.00 trillion a year earlier"},
		{-3e12, profit(-2e12), "Net loss for 9 months Rp3.00 trillion, wider than the loss of Rp2.00 trillion a year earlier"},
		{-3e12, profit(2e12), "Net loss for 9 months Rp3.00 trillion, reversing a profit of Rp2.00 trillion a year earlier"},
		{-3e12, nil, "Net loss for 9 months Rp3.00 trillion"},
		{5e12, profit(0), "Net profit for 9 months Rp5.00 trillion"},
	}
	for _, c := range cases {
		if got := profitPhraseEN("9 months", c.cur, c.prior, "IDR", ""); got != c.want {
			t.Errorf("profitPhraseEN(%v, %v) = %q, want %q", c.cur, c.prior, got, c.want)
		}
	}
}

func TestFormattingEnglish(t *testing.T) {
	cases := map[string]string{
		moneyEN(1039443469000000, "IDR"): "Rp1,039.44 trillion",
		moneyEN(45.2e9, "IDR"):           "Rp45.20 billion",
		moneyEN(-3123456, "IDR"):         "-Rp3.1 million",
		moneyEN(950, "IDR"):              "Rp950",
		moneyEN(2.5e9, "USD"):            "US$2.50 billion",
		moneyEN(12.3e6, "USD"):           "US$12.30 million",
		moneyEN(4500, "SGD"):             "SGD 4.5 thousand",
		perShareEN(1368, "IDR"):          "Rp1,368",
		perShareEN(12.5, "IDR"):          "Rp12.5",
		perShareEN(0.0123, "USD"):        "US$0.0123",
		perShareEN(-7, "IDR"):            "-Rp7",
		signedEN(12.34):                  "+12.3%",
		signedEN(-49.12):                 "-49.1%",
		signedEN(0.01):                   "0.0%",
		wordsEN(-3.9):                    "down 3.9%",
		wordsEN(0):                       "flat",
		percentEN(0.8528):                "85.3%",
		timesEN(0.6233):                  "0.62x",
		numberEN(-0.0001, 1):             "0.0",
		numberEN(1234567.891, 2):         "1,234,567.89",
	}
	for got, want := range cases {
		if got != want {
			t.Errorf("got %q, want %q", got, want)
		}
	}
}

func TestEnglishDocumentFitsTheDatabaseContract(t *testing.T) {
	q2, py := xbrltest.BankQ2(), xbrltest.BankQ3PriorYear()
	for _, doc := range []Document{buildEN(t, xbrltest.BankQ3(), &q2, &py), buildEN(t, xbrltest.General(), nil, nil)} {
		raw, err := json.Marshal(doc)
		if err != nil {
			t.Fatal(err)
		}
		var generic map[string]any
		_ = json.Unmarshal(raw, &generic)
		if generic["version"] != float64(1) || len(raw) > 32768 || len(doc.Blocks) == 0 || len(doc.Blocks) > 20 {
			t.Fatalf("document = %s", raw)
		}
		for _, field := range []string{doc.Title, doc.Headline} {
			if n := len([]rune(field)); n == 0 || n > 200 {
				t.Fatalf("field length %d: %q", n, field)
			}
		}
		if n := len([]rune(doc.Disclaimer)); n > 400 {
			t.Fatalf("disclaimer length %d", n)
		}
	}
}

func TestEnglishKeepsTheIndonesianStructure(t *testing.T) {
	q2, py := xbrltest.BankQ2(), xbrltest.BankQ3PriorYear()
	id, en := build(t, xbrltest.BankQ3(), &q2, &py), buildEN(t, xbrltest.BankQ3(), &q2, &py)
	if !reflect.DeepEqual(types(id), types(en)) || len(id.Blocks[1].Metrics) != len(en.Blocks[1].Metrics) ||
		len(id.Blocks[2].Items) != len(en.Blocks[2].Items) {
		t.Fatalf("structure differs: %v vs %v", types(id), types(en))
	}
	for i := range id.Blocks[1].Metrics {
		if a, b := id.Blocks[1].Metrics[i], en.Blocks[1].Metrics[i]; a.Trend != b.Trend {
			t.Fatalf("metric %d trend %q vs %q", i, a.Trend, b.Trend)
		}
	}
}
