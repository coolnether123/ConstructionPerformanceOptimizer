using Verse;

namespace ConstructionPerformanceOptimizer.Bootstrap
{
    [StaticConstructorOnStartup]
    internal static class ConstructionPerformanceOptimizerStartup
    {
        static ConstructionPerformanceOptimizerStartup()
        {
            Log.Message("[Construction Performance Optimizer] Vanilla construction active. CPO installs no construction patches.");
        }
    }
}
