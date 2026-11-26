using System;
using System.Collections.Generic;
using System.Reflection;
using System.Runtime.CompilerServices;
using HarmonyLib;
using RimWorld;
using Verse;
using Verse.AI;
using Verse.AI.Group;

namespace ConstructionPerformanceOptimizer.Continuation
{
    internal static class FrameContinuation
    {
        private const string Owner = "coolnether123.constructionperformanceoptimizer";
        private static readonly ConditionalWeakTable<Pawn_JobTracker, Placement> Waiting =
            new ConditionalWeakTable<Pawn_JobTracker, Placement>();
        private static FieldInfo validatorScanner;
        private static MethodInfo workValidator;
        private static MethodBase[] searchMethods;

        [ThreadStatic]
        private static Placement handoff;

        internal static void Install()
        {
            Type closure = typeof(JobGiver_Work).GetNestedType("<>c__DisplayClass3_1", BindingFlags.NonPublic);
            Type worker = typeof(RegionTraverser).GetNestedType("BFSWorker", BindingFlags.NonPublic);
            workValidator = closure?.GetMethod("<TryIssueJobPackage>g__Validator|0",
                BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic);
            validatorScanner = closure?.GetField("scanner", BindingFlags.Instance | BindingFlags.Public);
            MethodInfo endJob = AccessTools.DeclaredMethod(typeof(Pawn_JobTracker), nameof(Pawn_JobTracker.EndCurrentJob));
            MethodInfo search = AccessTools.DeclaredMethod(typeof(GenClosest), nameof(GenClosest.ClosestThingReachable));
            searchMethods = new MethodBase[]
            {
                search,
                endJob,
                workValidator,
                AccessTools.DeclaredMethod(typeof(JobGiver_Work), nameof(JobGiver_Work.TryIssueJobPackage)),
                AccessTools.DeclaredMethod(typeof(WorkGiver_Scanner), nameof(WorkGiver_Scanner.HasJobOnThing)),
                AccessTools.DeclaredMethod(typeof(WorkGiver_ConstructFinishFrames),
                    nameof(WorkGiver_ConstructFinishFrames.JobOnThing)),
                AccessTools.DeclaredMethod(typeof(GenClosest), "EarlyOutSearch"),
                AccessTools.DeclaredMethod(typeof(GenClosest), nameof(GenClosest.RegionwiseBFSWorker)),
                AccessTools.DeclaredMethod(typeof(RegionProcessorClosestThingReachable), "RegionProcessor"),
                AccessTools.DeclaredMethod(typeof(RegionProcessorClosestThingReachable), "ProcessThing"),
                AccessTools.DeclaredMethod(typeof(RegionProcessorClosestThingReachable), "SetParameters"),
                AccessTools.DeclaredMethod(typeof(RegionProcessorClosestThingReachable), "Clear"),
                AccessTools.DeclaredMethod(typeof(RegionTraverser), nameof(RegionTraverser.ShouldCountRegion)),
                worker == null ? null : AccessTools.DeclaredMethod(worker, "BreadthFirstTraverseWork"),
                AccessTools.DeclaredMethod(typeof(RegionTraverser), nameof(RegionTraverser.BreadthFirstTraverse),
                    new[] { typeof(Region), typeof(RegionProcessorDelegateCache), typeof(int), typeof(RegionType) }),
                AccessTools.DeclaredMethod(typeof(RegionTraverser), nameof(RegionTraverser.BreadthFirstTraverse),
                    new[] { typeof(Region), typeof(RegionEntryPredicate), typeof(RegionProcessor), typeof(int), typeof(RegionType) })
            };

            if (workValidator == null || validatorScanner?.FieldType != typeof(WorkGiver_Scanner) ||
                Array.IndexOf(searchMethods, null) >= 0)
            {
                Log.Message("[Construction Performance Optimizer] Using vanilla frame search: unsupported game API.");
                return;
            }

            var harmony = new Harmony(Owner);
            try
            {
                harmony.Patch(search, prefix: Hook(nameof(ContinueFrameSearch)));
                harmony.Patch(endJob, prefix: Hook(nameof(BeginEndJob)), postfix: Hook(nameof(RecordVanillaWait)),
                    finalizer: Hook(nameof(RestoreHandoff)));
                Log.Message("[Construction Performance Optimizer] Gated frame search active. Finish validation stays vanilla.");
            }
            catch (Exception ex)
            {
                harmony.Unpatch(search, HarmonyPatchType.All, Owner);
                harmony.Unpatch(endJob, HarmonyPatchType.All, Owner);
                Log.Warning("[Construction Performance Optimizer] Using vanilla frame search: " + ex.Message);
            }
        }

        private static HarmonyMethod Hook(string name) =>
            new HarmonyMethod(typeof(FrameContinuation), name) { priority = Priority.Last };

        private static void BeginEndJob(Pawn_JobTracker __instance, Pawn ___pawn, JobCondition condition,
            bool startNewJob, out EndJobState __state)
        {
            __state = new EndJobState { Previous = handoff };
            handoff = null;
            Job job = __instance.curJob;
            if (job == null)
            {
                return;
            }

            if (job.def == JobDefOf.Wait_MaintainPosture && Waiting.TryGetValue(__instance, out Placement prior))
            {
                Waiting.Remove(__instance);
                if (startNewJob && condition == JobCondition.Succeeded && prior.WaitJobId == job.loadID)
                {
                    handoff = prior;
                }
            }
            else if (startNewJob && condition == JobCondition.Succeeded && job.def == JobDefOf.PlaceNoCostFrame &&
                !job.playerForced && __instance.jobQueue.Count == 0 &&
                job.targetA.Thing is Frame frame && frame.Spawned && frame.def.entityDefToBuild is TerrainDef &&
                frame.TotalMaterialCost().Count == 0)
            {
                __state.Placed = frame;
                __state.Hour = GenLocalDate.HourOfDay(___pawn);
                __state.Assignment = ___pawn.timetable?.CurrentAssignment;
            }
        }

        private static void RecordVanillaWait(Pawn_JobTracker __instance, Pawn ___pawn, EndJobState __state)
        {
            Job wait = __instance.curJob;
            if (__state.Placed != null && wait?.def == JobDefOf.Wait_MaintainPosture && wait.expiryInterval == 1)
            {
                Waiting.Remove(__instance);
                Waiting.Add(__instance, new Placement(___pawn, __state.Placed, wait.loadID, __state.Hour,
                    __state.Assignment));
            }
        }

        private static void RestoreHandoff(EndJobState __state) => handoff = __state.Previous;

        private static bool ContinueFrameSearch(IntVec3 root, Map map, ThingRequest thingReq, PathEndMode peMode,
            TraverseParms traverseParams, float maxDistance, ref Predicate<Thing> validator,
            IEnumerable<Thing> customGlobalSearchSet, int searchRegionsMin, int searchRegionsMax,
            bool forceAllowGlobalSearch, RegionType traversableRegionTypes, bool ignoreEntirelyForbiddenRegions,
            bool lookInHaulSources, ref Thing __result)
        {
            Placement placement = handoff;
            Pawn pawn = traverseParams.pawn;
            if (placement == null || placement.Considered || placement.Pawn != pawn ||
                thingReq.group != ThingRequestGroup.BuildingFrame || thingReq.singleDef != null ||
                validator?.Method != workValidator ||
                !(validatorScanner.GetValue(validator.Target) is WorkGiver_ConstructFinishFrames scanner) ||
                scanner.GetType() != typeof(WorkGiver_ConstructFinishFrames) ||
                scanner.def.defName != "ConstructFinishFrames")
            {
                return true;
            }

            placement.Considered = true;
            Frame frame = placement.Frame;
            if (searchRegionsMin != 0 || searchRegionsMax != -1 || forceAllowGlobalSearch ||
                traversableRegionTypes != RegionType.Set_Passable || peMode != PathEndMode.Touch ||
                maxDistance != 9999f || customGlobalSearchSet != null || ignoreEntirelyForbiddenRegions ||
                lookInHaulSources || DebugViewSettings.drawRegionTraversal ||
                traverseParams.mode != TraverseMode.ByPawn || !thingReq.CanBeFoundInRegion ||
                !frame.Spawned || frame.Map != map || pawn.Position != root || pawn.Map != map ||
                (frame.Position - root).LengthHorizontalSquared > 2 || !root.InBounds(map) ||
                map.listerThings.ThingsMatching(thingReq).Count == 0)
            {
                return true;
            }

            Region region = root.GetRegion(map, traversableRegionTypes);
            if (region == null || region.IsDoorway || !region.Allows(traverseParams, isDestination: true))
            {
                return true;
            }

            List<Thing> localFrames = region.ListerThings.ThingsMatching(thingReq);
            if (localFrames.Count != 1 || localFrames[0] != frame || HasForeignSearchPatch() ||
                !CanContinue(pawn, frame, scanner, placement) ||
                !ReachabilityWithinRegion.ThingFromRegionListerReachable(frame, region, peMode, pawn))
            {
                return true;
            }

            // Vanilla reached this scanner after all earlier work givers declined. Its search
            // starts in this region and stops here as soon as this sole candidate passes validation.
            // JobGiver_Work still issues the actual job, including the ordinary JobOnThing call.
            if (!FirstFrameSearch.AcceptOrReplay<Thing>(frame, ref validator))
            {
                return true;
            }

            __result = frame;
            return false;
        }

        private static bool CanContinue(Pawn pawn, Frame frame, WorkGiver scanner, Placement placement)
        {
            if (pawn.jobs.jobQueue.Count != 0 || !pawn.IsColonist || pawn.Drafted || pawn.InMentalState ||
                pawn.mindState.duty != null || pawn.GetLord() != null || pawn.IsCarrying() ||
                pawn.workSettings == null || !pawn.workSettings.WorkGiversInOrderNormal.Contains(scanner) ||
                pawn.workSettings.WorkGiversInOrderEmergency.Contains(scanner) ||
                !frame.Position.InAllowedArea(pawn) || frame.IsForbidden(pawn) ||
                frame.Position.GetDangerFor(pawn, frame.Map) != Danger.None || !pawn.CanReserve(frame) ||
                GenConstruct.FirstBlockingThing(frame, pawn) != null)
            {
                return false;
            }

            var timetable = pawn.timetable;
            int hour = GenLocalDate.HourOfDay(pawn);
            TimeAssignmentDef assignment = timetable?.CurrentAssignment;
            if (timetable == null || hour != placement.Hour || assignment != placement.Assignment ||
                (assignment != TimeAssignmentDefOf.Anything && assignment != TimeAssignmentDefOf.Work) ||
                timetable.GetAssignment((hour + 23) % 24) != assignment ||
                timetable.GetAssignment((hour + 1) % 24) != assignment)
            {
                return false;
            }

            return !(pawn.needs.food?.CurLevelPercentage < pawn.RaceProps.FoodLevelPercentageWantEat) &&
                !(pawn.needs.rest?.CurLevel < 0.3f) && !(pawn.needs.joy?.CurLevel < 0.35f);
        }

        private static bool HasForeignSearchPatch()
        {
            foreach (MethodBase method in searchMethods)
            {
                Patches patches = Harmony.GetPatchInfo(method);
                if (patches == null)
                {
                    continue;
                }

                foreach (string owner in patches.Owners)
                {
                    if (owner != Owner)
                    {
                        return true;
                    }
                }
            }
            return false;
        }

        private sealed class Placement
        {
            internal readonly Pawn Pawn;
            internal readonly Frame Frame;
            internal readonly int WaitJobId;
            internal readonly int Hour;
            internal readonly TimeAssignmentDef Assignment;
            internal bool Considered;

            internal Placement(Pawn pawn, Frame frame, int waitJobId, int hour, TimeAssignmentDef assignment)
            {
                Pawn = pawn;
                Frame = frame;
                WaitJobId = waitJobId;
                Hour = hour;
                Assignment = assignment;
            }
        }

        private struct EndJobState
        {
            internal Placement Previous;
            internal Frame Placed;
            internal int Hour;
            internal TimeAssignmentDef Assignment;
        }
    }
}
