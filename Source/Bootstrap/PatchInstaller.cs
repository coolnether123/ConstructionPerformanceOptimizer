using System;
using ConstructionPerformanceOptimizer.Compatibility;
using ConstructionPerformanceOptimizer.Infrastructure;
using ConstructionPerformanceOptimizer.Patches;
using HarmonyLib;
using Verse;

namespace ConstructionPerformanceOptimizer.Bootstrap
{
    /// <summary>
    /// Installs independent patch features in a safety-aware order.
    /// </summary>
    internal static class PatchInstaller
    {
        internal static void Install()
        {
            var harmony = new Harmony(Continuation.FrameContinuation.Owner);
            ValidationPatchCompatibilityReport compatibility;
            try
            {
                compatibility = ValidationPatchCompatibility.Inspect(
                    harmony.Id);
            }
            catch (Exception exception)
            {
                Log.Error(
                    "[Construction Performance Optimizer] Disabled broad validation: " +
                    $"compatibility inspection failed.\n{exception}");
                compatibility = new ValidationPatchCompatibilityReport(
                    new[] { "inspection failed" },
                    Array.Empty<string>());
            }

            // The broad cadence and its final completion guard are a dependent pair. A foreign
            // patch on the exact validation predicate disables both. Patches on methods that
            // our wrappers still call remain composed; the transpilers themselves verify that
            // the exact vanilla call sites survived that composition.
            bool completionGuard = compatibility.AllowsBroadThrottle &&
                TryPatch(harmony, typeof(FinishFrameCompletionGuardPatch));
            bool validationThrottle = completionGuard &&
                TryPatch(harmony, typeof(FinishFrameValidationThrottlePatch));

            if (completionGuard && !validationThrottle)
            {
                // The guard exists only to make the cadence throttle safe. If the second half
                // cannot install, remove our ownership from both exact targets and leave
                // vanilla construction behavior intact rather than running a partial pair.
                harmony.Unpatch(
                    FinishFrameMethodTargets.CompletionAction(),
                    HarmonyPatchType.All,
                    harmony.Id);
                harmony.Unpatch(
                    FinishFrameMethodTargets.ValidationPredicate(),
                    HarmonyPatchType.All,
                    harmony.Id);
                completionGuard = false;
            }

            Log.Message("[Construction Performance Optimizer] " +
                $"validation throttle={(validationThrottle ? "on" : "off")}, " +
                $"completion guard={(completionGuard ? "on" : "off")}; {compatibility}.");
        }

        private static bool TryPatch(Harmony harmony, Type patchType)
        {
            try
            {
                harmony.CreateClassProcessor(patchType).Patch();
                return true;
            }
            catch (Exception exception)
            {
                Log.Error(
                    $"[Construction Performance Optimizer] Disabled {patchType.Name}: " +
                    $"the expected RimWorld method shape was not found.\n{exception}");
                return false;
            }
        }
    }
}
