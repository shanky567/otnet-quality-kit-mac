---
name: write-tests
description: Write or improve unit and integration tests for C# (xUnit) and JavaScript code. Use when asked to add tests, when code changed without tests, or when coverage or mutation score is too low.
---

# Write tests

## C# conventions

- xUnit, one test class per class under test: `OrderServiceTests` in `<Project>.Tests`, same namespace.
- Name: `Method_Scenario_ExpectedResult`, e.g. `CalculateTotal_EmptyCart_ReturnsZero`.
- Structure every test as **Arrange – Act – Assert**, one behaviour per test.
- Mock interfaces (NSubstitute), never the class under test. Inject `TimeProvider` instead of using the clock.
- Use `[Theory]` + `[InlineData]` for the same behaviour with different inputs.
- Integration tests: `WebApplicationFactory` and Testcontainers (real SQL Server); mark them
  `[Trait("Category", "Integration")]` so the fast pre-push run can skip them.

## What to cover (in this order)

1. The happy path.
2. Edge cases: null, empty, zero, negative, boundary values, duplicates.
3. Failure paths: exceptions thrown, dependency failures, not-found, validation errors.
4. Every branch of every new `if`/`switch` in the change.

## Make the tests real

- Each test must fail if the behaviour breaks. Assert on results and state, not only "no exception".
- Mutation testing checks this (`dotnet stryker`); a surviving mutant means a missing assertion.
- No `Thread.Sleep`, no real network, no dependence on test order or the current time.

## Steps

1. Read the code under test and its existing tests.
2. List the cases above for it, then write them.
3. Run `dotnet test` and make sure they pass, then briefly try breaking the code to see one fail.
