[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/TheBenMeadows/proofmark/badge)](https://scorecard.dev/viewer/?uri=github.com/TheBenMeadows/proofmark)

# proofmark

proofmark is a property-based testing library for Gno. A test states a property that code must keep, proofmark generates inputs, and when an input breaks the property it reduces that input to the smallest one that still fails. It can also test a stateful realm against a model by running random sequences of calls.

Run against the official `gno.land/p/nt/grc20/v0` ledger, proofmark confirmed that balances, allowances, the total supply and every returned error match a plain model over 300 random sequences of mints, burns, transfers, approvals and delegated transfers. It also found one inconsistency in that ledger and reduced it from a 7-step sequence to one call: after `Mint(addr, 0)`, `KnownAccounts()` counts an address whose balance is 0. See [the finding](#finding-in-the-official-grc20-ledger).

- Package: `gno.land/p/g1fd6tza6czancjdkyjxktg95pe7fqca4z9wfgcm/proofmark`
- Live demo realm: `gno.land/r/g1fd6tza6czancjdkyjxktg95pe7fqca4z9wfgcm/proofmarklab`
- Testnet: Onyx (`onyx-1`)

## Install

Import the package in a `_test.gno` file or in a realm:

```go
import "gno.land/p/g1fd6tza6czancjdkyjxktg95pe7fqca4z9wfgcm/proofmark"
```

proofmark depends only on the standard library packages `chain`, `errors`, `strconv` and `strings`. It does not import `testing`, so the same code runs in a test and inside a transaction.

## Test a property

A property is a function that receives one value per generator and returns `nil` when the property holds.

```go
func TestReverseTwiceIsIdentity(t *testing.T) {
	proofmark.ForAll(t, proofmark.Config{}, []proofmark.Gen{proofmark.ASCII(40)}, func(args []any) error {
		s := args[0].(string)
		if reverse(reverse(s)) != s {
			return errors.New("reversing twice changed the string")
		}
		return nil
	})
}
```

If the property fails, the test fails with a report like this one:

```
property failed on case 23 (seed 1)
  counterexample: (100)
  failure:        too big
  shrunk 9 times from (734219)
```

A panic inside a property counts as a failure, and the report gives the panic message.

## Test a stateful realm

A `Machine` describes a system and a model of it. proofmark runs random sequences of commands against both and compares them after every step.

```go
m := proofmark.Machine{
	Init: func() (any, any) { return newModel(), newLedger() },
	Commands: []proofmark.Command{
		{
			Name: "Transfer",
			Args: []proofmark.Gen{proofmark.Actors(3), proofmark.Actors(3), proofmark.IntRange(0, 100)},
			Run:  func(sut any, args []any) (any, error) { return nil, sut.(*ledger).Transfer(...) },
			Post: func(model any, args []any, res any, err error) error { /* compare err with the model */ },
			Next: func(model any, args []any, res any, err error) any { /* update the model */ },
		},
		// more commands
	},
	Invariant: func(model, sut any) error { /* compare every balance */ },
}
proofmark.ForAllSequences(t, proofmark.Config{Runs: 300}, m)
```

Each command has these parts:

- `Args`: generators for the command's arguments.
- `Pre` (optional): a condition on the model. proofmark does not generate a step whose condition is false.
- `Run`: performs the command on the system. A panic is caught and passed to `Post` as an error, because Gno code often rejects a call by panicking.
- `Post` (optional): compares what the system did with what the model predicts.
- `Next` (optional): returns the model's state after the step.

`Invariant` runs after every step. When a sequence fails, proofmark removes steps, then simplifies arguments one at a time, then replaces every occurrence of one value together. The report lists the shortest sequence it found:

```
sequence failed on run 9 (seed 7)
  1. Mint(actor0, 1)
  2. Transfer(actor0, actor0, 1)
  failure: invariant broken: actor0 holds 2, should hold 1
  shrunk 4 times from a sequence of 3 steps
```

## Generators

| Generator | Values | Shrinks toward |
|---|---|---|
| `IntRange(lo, hi)` | `int64` in `[lo, hi]`, with extra weight on the ends and on the value nearest zero | zero, or the end of the range nearest zero |
| `Bool()` | `true`, `false` | `false` |
| `StringOf(alphabet, maxLen)`, `ASCII(maxLen)` | strings of at most `maxLen` characters | shorter strings, then the first character of the alphabet |
| `OneOf(values...)`, `Labeled(labels, values)` | one of the listed values | values listed earlier |
| `Actors(n)` | one of `n` fixed, valid addresses, printed as `actor0`, `actor1`, ... | `actor0` |
| `SliceOf(elem, maxLen)` | `[]any` of at most `maxLen` elements | fewer elements, then simpler elements |

A custom generator is any type with the three methods of the `Gen` interface: `Generate`, `Shrink` and `Format`.

## Configuration and replay

`Config` has four fields. The zero value uses the defaults.

| Field | Default | Meaning |
|---|---|---|
| `Runs` | 100 | Cases (or sequences) to try. |
| `Seed` | 1 | Start of the random sequence. Every report prints its seed. |
| `MaxSize` | 30 | Size passed to generators on the last case. Sizes grow from 0 up to it. |
| `MaxShrinks` | 500 | Candidates the shrinker can try after a failure. |

The random source is deterministic. A failure reproduces exactly when the test runs again with the seed from its report.

## The demo realm

`proofmarklab` holds a small token ledger with one planted bug: a transfer from an address to itself credits the balance without debiting it. `Hunt(seed)` runs proofmark against that ledger inside the transaction, stores the result, and `Render` shows it. `HuntFixed(seed)` runs the same test against the corrected ledger, where every sequence passes. Each hunt tries 100 sequences and uses about 23 million gas.

Call a hunt from the realm page with the `Hunt` action, or with gnokey:

```
gnokey maketx call -pkgpath gno.land/r/g1fd6tza6czancjdkyjxktg95pe7fqca4z9wfgcm/proofmarklab \
  -func Hunt -args 42 -gas-fee 2000000ugnot -gas-wanted 300000000 \
  -broadcast -chainid onyx-1 -remote https://rpc.onyx.testnets.gno.land:443 <key>
```

## Finding in the official grc20 ledger

`checks/grc20/grc20_test.gno` tests `gno.land/p/nt/grc20/v0` against a model. `TestLedgerMatchesModel` passes: the ledger agrees with the model on every balance, allowance, total and returned error. `TestKnownAccountsFinding` states that `KnownAccounts()` equals the number of addresses that hold a balance, and proofmark reduces the failure to one call:

```
sequence failed on run 1 (seed 1)
  1. Mint(actor0, 0)
  failure: invariant broken: KnownAccounts is 1 but 0 addresses hold a balance
  shrunk 4 times from a sequence of 7 steps
```

The ledger removes an address when a transfer or a burn takes its balance to zero, but `Mint` and `Transfer` with an amount of 0 store a zero balance for the recipient. The same address then also returns `true` from `HasAddr`. Balances and the total supply stay correct. The behavior is present on the current `master` branch. A search of the open and closed issues and pull requests of `gnolang/gno` found no earlier report.

## Tests

Each package has its own tests. From the repository root:

```
cd p/proofmark && gno test .
cd checks/grc20 && gno test .
cd r/proofmarklab && gno test .
```

`tools/mutate.py` plants 13 deliberate bugs in the library, one at a time, and runs its tests against each. The current tests catch all 13.

## License

MIT. See [LICENSE](LICENSE).
