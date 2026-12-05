using Verse;

namespace ConstructionPerformanceOptimizer.Bootstrap
{
    [StaticConstructorOnStartup]
    internal static class ConstructionPerformanceOptimizerStartup
    {
        static ConstructionPerformanceOptimizerStartup()
        {
            LongEventHandler.ExecuteWhenFinished(Continuation.FrameContinuation.Install);
#if RW_VALIDATION_THROTTLE
            LongEventHandler.ExecuteWhenFinished(PatchInstaller.Install);
#endif
        }
    }
}
