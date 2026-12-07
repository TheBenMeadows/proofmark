package grc20check

import (
	"errors"
	"strconv"
	"testing"

	"gno.land/p/g1fd6tza6czancjdkyjxktg95pe7fqca4z9wfgcm/proofmark"
	"gno.land/p/nt/grc20/v0"
	"gno.land/p/nt/seqid/v0"
)

const actors = 4

// ledgerModel is what a GRC20 ledger should be: balances, allowances and a
// total, with no storage details.
type ledgerModel struct {
	balances   map[address]int64
	allowances map[string]int64
	total      int64
}

func allowanceKey(owner, spender address) string {
	return string(owner) + ":" + string(spender)
}

// system is the real ledger under test.
type system struct {
	tok *grc20.Token
	led *grc20.PrivateLedger
}

var nextTokenID seqid.ID

// freshTokenID gives every ledger of a run its own token id.
func freshTokenID() seqid.ID {
	nextTokenID++
	return nextTokenID
}

// newLedger builds a fresh official grc20 token. The cross call gives NewToken
// the realm context it requires.
func newLedger(id seqid.ID, rlm realm) *system {
	s := &system{}
	func(cur realm) {
		s.tok, s.led = grc20.NewToken("Check", "CHK", 6, id, cur)
	}(cross(rlm))
	return s
}

// expect returns nil when the ledger's error matches the model's prediction.
func expect(got, want error) error {
	if got == want {
		return nil
	}
	text := func(e error) string {
		if e == nil {
			return "success"
		}
		return e.Error()
	}
	return errors.New("ledger returned " + text(got) + ", model expected " + text(want))
}

func ledgerMachine(invariant func(m *ledgerModel, s *system) error, rlm realm) proofmark.Machine {
	actor := proofmark.Actors(actors)
	amount := proofmark.IntRange(0, 1500)
	return proofmark.Machine{
		Init: func() (any, any) {
			return &ledgerModel{balances: map[address]int64{}, allowances: map[string]int64{}}, newLedger(freshTokenID(), rlm)
		},
		MaxSteps: 25,
		Commands: []proofmark.Command{
			{
				Name: "Mint",
				Args: []proofmark.Gen{actor, amount},
				Run: func(sut any, args []any) (any, error) {
					return nil, sut.(*system).led.Mint(args[0].(address), args[1].(int64))
				},
				Post: func(model any, args []any, res any, err error) error { return expect(err, nil) },
				Next: func(model any, args []any, res any, err error) any {
					m := model.(*ledgerModel)
					m.balances[args[0].(address)] += args[1].(int64)
					m.total += args[1].(int64)
					return m
				},
			},
			{
				Name: "Burn",
				Args: []proofmark.Gen{actor, amount},
				Run: func(sut any, args []any) (any, error) {
					return nil, sut.(*system).led.Burn(args[0].(address), args[1].(int64))
				},
				Post: func(model any, args []any, res any, err error) error {
					m := model.(*ledgerModel)
					if m.balances[args[0].(address)] < args[1].(int64) {
						return expect(err, grc20.ErrInsufficientBalance)
					}
					return expect(err, nil)
				},
				Next: func(model any, args []any, res any, err error) any {
					m := model.(*ledgerModel)
					if err == nil {
						m.balances[args[0].(address)] -= args[1].(int64)
						m.total -= args[1].(int64)
					}
					return m
				},
			},
			{
				Name: "Transfer",
				Args: []proofmark.Gen{actor, actor, amount},
				Run: func(sut any, args []any) (any, error) {
					return nil, sut.(*system).led.Transfer(args[0].(address), args[1].(address), args[2].(int64))
				},
				Post: func(model any, args []any, res any, err error) error {
					m := model.(*ledgerModel)
					from, to, n := args[0].(address), args[1].(address), args[2].(int64)
					switch {
					case from == to:
						return expect(err, grc20.ErrCannotTransferToSelf)
					case m.balances[from] < n:
						return expect(err, grc20.ErrInsufficientBalance)
					}
					return expect(err, nil)
				},
				Next: func(model any, args []any, res any, err error) any {
					m := model.(*ledgerModel)
					if err == nil {
						m.balances[args[0].(address)] -= args[2].(int64)
						m.balances[args[1].(address)] += args[2].(int64)
					}
					return m
				},
			},
			{
				Name: "Approve",
				Args: []proofmark.Gen{actor, actor, amount},
				Run: func(sut any, args []any) (any, error) {
					return nil, sut.(*system).led.Approve(args[0].(address), args[1].(address), args[2].(int64))
				},
				Post: func(model any, args []any, res any, err error) error { return expect(err, nil) },
				Next: func(model any, args []any, res any, err error) any {
					m := model.(*ledgerModel)
					m.allowances[allowanceKey(args[0].(address), args[1].(address))] = args[2].(int64)
					return m
				},
			},
			{
				Name: "TransferFrom",
				Args: []proofmark.Gen{actor, actor, actor, amount},
				Run: func(sut any, args []any) (any, error) {
					return nil, sut.(*system).led.TransferFrom(args[0].(address), args[1].(address), args[2].(address), args[3].(int64))
				},
				Post: func(model any, args []any, res any, err error) error {
					m := model.(*ledgerModel)
					owner, spender, to, n := args[0].(address), args[1].(address), args[2].(address), args[3].(int64)
					switch {
					case owner == to:
						return expect(err, grc20.ErrCannotTransferToSelf)
					case m.balances[owner] < n:
						return expect(err, grc20.ErrInsufficientBalance)
					case m.allowances[allowanceKey(owner, spender)] < n:
						return expect(err, grc20.ErrInsufficientAllowance)
					}
					return expect(err, nil)
				},
				Next: func(model any, args []any, res any, err error) any {
					m := model.(*ledgerModel)
					if err == nil {
						owner, spender, to, n := args[0].(address), args[1].(address), args[2].(address), args[3].(int64)
						m.balances[owner] -= n
						m.balances[to] += n
						m.allowances[allowanceKey(owner, spender)] -= n
					}
					return m
				},
			},
		},
		Invariant: func(model any, sut any) error {
			return invariant(model.(*ledgerModel), sut.(*system))
		},
	}
}

// accounting checks every balance, every allowance and the total supply
// against the model, and that the balances add up to the supply.
func accounting(m *ledgerModel, s *system) error {
	var sum int64
	for i := 0; i < actors; i++ {
		a := proofmark.Actor(i)
		if got, want := s.tok.BalanceOf(a), m.balances[a]; got != want {
			return errors.New("balance of actor" + strconv.Itoa(i) + " is " + strconv.FormatInt(got, 10) + ", model says " + strconv.FormatInt(want, 10))
		}
		sum += s.tok.BalanceOf(a)
		for j := 0; j < actors; j++ {
			b := proofmark.Actor(j)
			if got, want := s.tok.Allowance(a, b), m.allowances[allowanceKey(a, b)]; got != want {
				return errors.New("allowance actor" + strconv.Itoa(i) + "->actor" + strconv.Itoa(j) + " is " + strconv.FormatInt(got, 10) + ", model says " + strconv.FormatInt(want, 10))
			}
		}
	}
	if s.tok.TotalSupply() != m.total || sum != m.total {
		return errors.New("total supply " + strconv.FormatInt(s.tok.TotalSupply(), 10) + ", balances sum to " + strconv.FormatInt(sum, 10) + ", model says " + strconv.FormatInt(m.total, 10))
	}
	return nil
}

// The official grc20 ledger must agree with the model on every balance,
// allowance, total and returned error, over random sequences of all five
// operations including the rejected ones.
func TestLedgerMatchesModel(cur realm, t *testing.T) {
	proofmark.ForAllSequences(t, proofmark.Config{Runs: 300, MaxShrinks: 1500}, ledgerMachine(accounting, cur))
}

// knownAccountsAreHolders states that KnownAccounts counts exactly the
// addresses that hold a balance.
func knownAccountsAreHolders(m *ledgerModel, s *system) error {
	if err := accounting(m, s); err != nil {
		return err
	}
	holders := 0
	for _, b := range m.balances {
		if b > 0 {
			holders++
		}
	}
	if got := s.tok.KnownAccounts(); got != holders {
		return errors.New("KnownAccounts is " + strconv.Itoa(got) + " but " + strconv.Itoa(holders) + " addresses hold a balance")
	}
	return nil
}

// TestKnownAccountsFinding documents a small inconsistency proofmark found in
// the official ledger: an account that is drained to zero is removed, but a
// zero-amount Mint or Transfer adds an entry for an address with no balance.
// The test passes while that behaviour is present and prints the shortest
// sequence that shows it.
func TestKnownAccountsFinding(cur realm, t *testing.T) {
	res := proofmark.CheckMachine(proofmark.Config{Runs: 300, MaxShrinks: 1500}, ledgerMachine(knownAccountsAreHolders, cur))
	if res.OK {
		t.Fatalf("KnownAccounts matched the number of holders in every sequence: the finding no longer reproduces")
	}
	t.Logf("%s", res.Report())
}
