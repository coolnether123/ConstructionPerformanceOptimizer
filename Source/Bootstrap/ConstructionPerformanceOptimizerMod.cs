using Verse;

namespace ConstructionPerformanceOptimizer.Bootstrap
{
    [StaticConstructorOnStartup]
    internal static class ConstructionPerformanceOptimizerStartup
    {
        static ConstructionPerformanceOptimizerStartup()
        {
#if GATED_CONTINUATION
            LongEventHandler.ExecuteWhenFinished(Continuation.FrameContinuation.Install);
#else
            Log.Message("[Construction Performance Optimizer] Vanilla construction active. CPO installs no construction patches.");
#endif
        }
    }
}
