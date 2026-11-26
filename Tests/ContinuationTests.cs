using System;
using ConstructionPerformanceOptimizer.Continuation;

var tests = new Action[] { AcceptsSingleton, ReplaysFirstRejectionOnly, ReplaysFirstExceptionOnly };
int failures = 0;
foreach (Action test in tests)
{
    try
    {
        test();
    }
    catch (Exception failure)
    {
        failures++;
        Console.Error.WriteLine($"{test.Method.Name}: {failure.Message}");
    }
}
Console.WriteLine($"Continuation: {tests.Length - failures} passed, {failures} failed.");
return failures == 0 ? 0 : 1;

static void AcceptsSingleton()
{
    var frame = new object();
    int calls = 0;
    Predicate<object> original = candidate =>
    {
        calls++;
        return ReferenceEquals(candidate, frame);
    };
    Predicate<object> validator = original;
    Require(FirstFrameSearch.AcceptOrReplay(frame, ref validator), "The eligible frame was rejected.");
    Require(calls == 1 && validator == original, "The successful search changed how validation is called.");
}

static void ReplaysFirstRejectionOnly()
{
    var frame = new object();
    var other = new object();
    int attempts = 0;
    Predicate<object> validator = candidate => ReferenceEquals(candidate, other) || ++attempts > 1;

    Require(!FirstFrameSearch.AcceptOrReplay(frame, ref validator), "An initial rejection must fall back.");
    Require(!validator(frame) && attempts == 1, "The fallback repeated the first validation.");
    Require(validator(other) && attempts == 1, "The fallback changed another candidate's validation.");
    Require(validator(frame) && attempts == 2, "A later visit did not recheck the frame.");
}

static void ReplaysFirstExceptionOnly()
{
    var frame = new object();
    var expected = new InvalidOperationException("Original validator failure.");
    int attempts = 0;
    Predicate<object> validator = _ => ++attempts == 1 ? throw expected : true;
    Require(!FirstFrameSearch.AcceptOrReplay(frame, ref validator), "A failed validation must fall back.");
    try
    {
        validator(frame);
        throw new Exception("Fallback lost the validator exception.");
    }
    catch (InvalidOperationException actual) when (ReferenceEquals(actual, expected))
    {
        Require(attempts == 1, "Fallback threw a new validation exception.");
    }
    Require(validator(frame) && attempts == 2, "The exception was replayed more than once.");
}

static void Require(bool condition, string message)
{
    if (!condition)
    {
        throw new Exception(message);
    }
}
