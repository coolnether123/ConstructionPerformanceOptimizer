using System;
using System.Collections.Generic;
using System.Reflection;
using RimWorld;
using Verse;
using Verse.AI;

namespace HarmonyLib
{
    internal sealed class Harmony
    {
        public static int InstallCount;
        public static MethodInfo Postfix;
        public Harmony(string owner) { }
        public void Patch(MethodInfo original, HarmonyMethod postfix)
        {
            InstallCount++;
            Postfix = postfix.Method;
        }
    }

    internal sealed class HarmonyMethod
    {
        public int priority;
        public readonly MethodInfo Method;
        public HarmonyMethod(Type type, string name) =>
            Method = type.GetMethod(name, BindingFlags.Static | BindingFlags.NonPublic);
    }

    internal static class Priority
    {
        public const int Last = 0;
    }

    internal static class AccessTools
    {
        public static MethodInfo DeclaredMethod(Type type, string name, Type[] signature = null) =>
            type.GetMethod(name, BindingFlags.Instance | BindingFlags.NonPublic,
                binder: null, signature ?? Type.EmptyTypes, modifiers: null);
    }
}

#if RW_LUDEON_TK
namespace LudeonTK
#else
namespace Verse
#endif
{
    internal sealed class DebugActionAttribute : Attribute
    {
        public DebugActionAttribute(string category, string name) { }
    }
}

namespace Verse
{
    internal static class Log
    {
        public static string LastMessage;
        public static void Message(string message) => LastMessage = message;
        public static void Warning(string message) => throw new InvalidOperationException(message);
    }

    internal static class DefDatabase<T> where T : new()
    {
        public static readonly T Value = new T();
        public static T GetNamedSilentFail(string name) => Value;
    }

    internal record struct IntVec3(int X)
    {
        public static IntVec3 operator +(IntVec3 a, IntVec3 b) => new IntVec3(a.X + b.X);
        public bool InBounds(Map map) => !map.OutOfBounds.Contains(this);
        public bool InAllowedArea(Pawn pawn)
        {
            var area = pawn.playerSettings.EffectiveAreaRestrictionInPawnCurrentMap;
            return area == null || area.Cells.Count == 0 || area[this];
        }
        public List<Thing> GetThingList(Map map) =>
            map.Things.TryGetValue(this, out var things) ? things : Empty;
        public Danger GetDangerFor(Pawn pawn, Map map) => map.Dangers.GetValueOrDefault(this);
        private static readonly List<Thing> Empty = new List<Thing>();
    }

    internal static class GenRadial
    {
        public static readonly IntVec3[] RadialPattern = { new(0), new(1), new(-1), new(2), new(-2), new(8), new(9) };
        public static int NumCellsInRadius(float radius)
        {
            int outside = Array.FindIndex(RadialPattern, cell => Math.Abs(cell.X) > radius);
            return outside == -1 ? RadialPattern.Length : outside;
        }
    }

    internal sealed class Map
    {
        public readonly AreaManager areaManager = new();
        public readonly ListerThings listerThings = new();
        public readonly MapPawns mapPawns = new();
        public readonly Dictionary<IntVec3, List<Thing>> Things = new();
        public readonly Dictionary<IntVec3, Danger> Dangers = new();
        public readonly HashSet<IntVec3> OutOfBounds = new();
    }

    internal sealed class AreaManager
    {
        public Area Home = new();
    }

    internal sealed class Area
    {
        public readonly HashSet<IntVec3> Cells = new();
        public bool this[IntVec3 cell] => Cells.Contains(cell);
    }

    internal sealed class ListerThings
    {
        public readonly List<Thing> Fires = new();
        public List<Thing> ThingsOfDef(ThingDef def) => Fires;
    }

    internal sealed class MapPawns
    {
        public readonly List<Pawn> AllPawnsSpawned = new();
    }

    internal static class GenLocalDate
    {
        public static int DayTick(Pawn pawn) => pawn.DayTick;
    }

    internal static class Find
    {
        public static readonly TestTickManager TickManager = new();
    }

    internal sealed class TestTickManager
    {
        public int TicksGame = 100000;
    }

    internal static class Prefs
    {
        public static bool DevMode { get; set; }
    }

    internal class Thing
    {
        public ThingDef Stuff;
        public Map Map;
        public IntVec3 Position;
        public IntVec3 PositionHeld => Position;
        public ThingDef def;
        public object Faction;
        public bool Spawned = true;
        public bool Forbidden;
        public bool Burning;
        public bool Reservable = true;
        public bool Reachable = true;
        public bool IsForbidden(Pawn pawn) => Forbidden;
        public bool IsBurning() => Burning;
    }

    internal class ThingDef
    {
        public object entityDefToBuild;
    }

    internal static class ThingDefOf
    {
        public static readonly ThingDef Fire = new();
    }

    internal sealed class Pawn : Thing
    {
        public Pawn() => Map = new Map();
        public readonly JobTracker jobs = new();
        public readonly MindState mindState = new();
        public readonly WorkSettings workSettings = new();
        public NeedTracker needs = new();
        public readonly HealthTracker health = new();
        public readonly RaceProperties RaceProps = new();
        public Timetable timetable = new();
        public readonly PlayerSettings playerSettings = new();
        public Job CurJob => jobs.Job;
        public bool Drafted;
        public bool InMentalState;
        public object Lord;
        public bool NeedsTending;
        public bool UrgentTending;
        public bool IsColonyMech { get; set; }
        public MechControlGroup ControlGroup { get; set; }
        public bool AutofeedJobAvailable { get; set; }
        public bool BabySafetyJobAvailable { get; set; }
        public bool ChemicalJobAvailable;
        public bool DependencyDue { get; set; }
        public bool DependencyJobAvailable { get; set; }
        public bool HemogenGene { get; set; }
        public bool HemogenJobAvailable { get; set; }
        public int DayTick = 12 * GenDate.TicksPerHour + 100;
        public int ReachChecks;
        public int EmergencyChecks;
        public MechControlGroup GetMechControlGroup() => ControlGroup;
        public bool CanReserve(Frame frame) => frame.Reservable;
        public bool CanReach(Frame frame, PathEndMode path, Danger danger)
        {
            ReachChecks++;
            return frame.Reachable;
        }
    }

    internal sealed class PlayerSettings
    {
        public Area EffectiveAreaRestrictionInPawnCurrentMap;
    }

    internal sealed class RaceProperties
    {
        public float FoodLevelPercentageWantEat = 0.35f;
        public bool Humanlike = true;
    }

    internal sealed class HealthTracker
    {
        public readonly HediffSet hediffSet = new();
    }

    internal sealed class HediffSet
    {
        public TemperatureInjuryStage TemperatureStage;
        public bool Labor { get; set; }
        public bool HasTemperatureInjury(TemperatureInjuryStage stage) => TemperatureStage >= stage;
        public bool InLabor() => Labor;
    }

    internal sealed class NeedTracker
    {
        public readonly Need food = new();
        public readonly Need rest = new();
        public readonly Need joy = new();
        public Need energy { get; set; }
        public bool ChemicalDesire;
    }

    internal sealed class Need
    {
        public float CurLevel = 1f;
        public float CurLevelPercentage => CurLevel;
    }

    internal sealed class MindState
    {
        public object duty;
        public ThinkNode lastJobGiver;
        public ThinkTreeDef lastJobGiverThinkTree;
#if RW_1_0
        public object lastGivenWorkType = new object();
#endif
        public readonly PriorityWork priorityWork = new();
    }

    internal sealed class PriorityWork
    {
        public bool IsPrioritized;
    }

    internal sealed class Timetable
    {
        private readonly TimeAssignmentDef[] assignments = new TimeAssignmentDef[24];

        public Timetable(TimeAssignmentDef assignment = null) =>
            Array.Fill(assignments, assignment ?? TimeAssignmentDefOf.Anything);

        public TimeAssignmentDef GetAssignment(int hour) => assignments[hour];
        public void SetAssignment(int hour, TimeAssignmentDef assignment) => assignments[hour] = assignment;
    }

    internal sealed class WorkSettings
    {
        public bool EverWork = true;
        public readonly List<WorkGiver> WorkGiversInOrderNormal = new();
        public readonly List<WorkGiver> WorkGiversInOrderEmergency = new();
    }

    internal sealed class JobDef { }

    internal sealed class JobTracker
    {
        public Job Job;
        public JobTag? Tag;
        public JobCondition EndCondition;
        public bool ReturnToPool { get; private set; }
        public ThinkNode Source;
        public ThinkTreeDef Tree;
        public readonly List<Job> jobQueue = new();
        public int Starts;

        public void StartJob(Job next, JobCondition condition, ThinkNode jobGiver, bool cancelBusyStances,
            ThinkTreeDef thinkTree, JobTag? tag
#if !RW_1_0
            , bool canReturnCurJobToPool
#endif
            )
        {
            Job = next;
            Source = jobGiver;
            Tree = thinkTree;
            Tag = tag;
            EndCondition = condition;
#if !RW_1_0
            ReturnToPool = canReturnCurJobToPool;
#endif
            Starts++;
        }
    }

    internal static class JobMaker
    {
        public static void ReturnToPool(Job job) { }
    }

    internal readonly record struct LocalTargetInfo(Thing Thing);
}

namespace Verse.AI
{
    internal sealed class Job
    {
        public JobDef def;
        public bool playerForced;
        public LocalTargetInfo targetA;
        public int startTick;
#if !RW_1_0
        public WorkGiverDef workGiverDef;
        public ThinkNode jobGiver;
        public ThinkTreeDef jobGiverThinkTree;
#endif
    }

    internal class ThinkNode { }
    internal class ThinkTreeDef { }

    internal abstract class ThinkNode_JobGiver : ThinkNode
    {
        public virtual float GetPriority(Pawn pawn) => 0f;
        protected virtual bool CanIssueJob(Pawn pawn) => false;
        public ThinkResult TryIssueJobPackage(Pawn pawn, JobIssueParams input) =>
            new(CanIssueJob(pawn) ? new Job() : null);
    }

    internal enum JobCondition { Succeeded }
    internal enum JobTag { Work }
    internal enum Danger { None, Some }
    internal enum PathEndMode { Touch }
    internal enum ToilCompleteMode { Instant }

    internal sealed class Toil
    {
        public Action initAction;
        public ToilCompleteMode defaultCompleteMode;
    }

    internal static class ToilMaker
    {
        public static Toil MakeToil(string name) => new();
    }

    internal struct JobIssueParams { }

    internal readonly record struct ThinkResult(Job Job)
    {
        public bool IsValid => Job != null;
    }
}

namespace Verse.AI.Group
{
    internal static class LordUtility
    {
        public static object GetLord(this Pawn pawn) => pawn.Lord;
    }
}

namespace RimWorld
{
    internal sealed class Fire : Thing
    {
    }

    internal class Frame : Thing
    {
        public bool HasJob = true;
        public bool OffersJob = true;
        public JobDef OfferedDef = JobDefOf.FinishFrame;
        public Frame OfferedTarget;
        public bool OfferedForced;
        public bool Completed = true;
        public List<object> MaterialsNeeded() => Completed ? new() : new() { new object() };
        public List<object> TotalMaterialCost() => ((TerrainDef)def.entityDefToBuild).CostListAdjusted(Stuff);
        public bool IsCompleted() => Completed;
    }

    internal sealed class TerrainDef
    {
        public bool HasMaterialCost;
        public List<object> CostListAdjusted(ThingDef stuff) => HasMaterialCost || stuff != null ? new() { new object() } : new();
    }

    internal static class GenDate
    {
        public const int TicksPerHour = 2500;
    }

    internal enum TemperatureInjuryStage { None, Initial, Serious }

    internal static class ModsConfig
    {
        public static bool BiotechActive = true;
    }

    internal static class MechWorkModeDefOf
    {
        public static readonly object Work = new();
    }

    internal sealed class MechControlGroup
    {
        public object WorkMode = MechWorkModeDefOf.Work;
        public float RechargeThreshold = 15f;
    }

    internal sealed class JobGiver_GetEnergy_Charger : ThinkNode_JobGiver
    {
        public override float GetPriority(Pawn pawn) =>
            pawn.needs.energy is { } energy && energy.CurLevel + 0.1f < pawn.ControlGroup.RechargeThreshold ? 9.5f : 0f;
    }

    internal sealed class JobGiver_BringBabyToSafety : ThinkNode_JobGiver
    {
        protected override bool CanIssueJob(Pawn pawn) => pawn.BabySafetyJobAvailable;
    }

    internal sealed class JobGiver_Autofeed : ThinkNode_JobGiver
    {
        protected override bool CanIssueJob(Pawn pawn) => pawn.AutofeedJobAvailable;
    }

    internal sealed class JobGiver_SatisfyChemicalNeed : ThinkNode_JobGiver
    {
        public override float GetPriority(Pawn pawn) => pawn.needs.ChemicalDesire ? 9.25f : 0f;
        protected override bool CanIssueJob(Pawn pawn) => pawn.ChemicalJobAvailable;
    }

    internal sealed class JobGiver_SatifyChemicalDependency : ThinkNode_JobGiver
    {
        public override float GetPriority(Pawn pawn) => pawn.DependencyDue ? 9.25f : 0f;
        protected override bool CanIssueJob(Pawn pawn) => pawn.DependencyJobAvailable;
    }

    internal sealed class JobGiver_GetHemogen : ThinkNode_JobGiver
    {
        public override float GetPriority(Pawn pawn) => pawn.HemogenGene ? 9.1f : 0f;
        protected override bool CanIssueJob(Pawn pawn) => pawn.HemogenJobAvailable;
    }
    internal sealed class TimeAssignmentDef { }

    internal static class TimeAssignmentDefOf
    {
        public static readonly TimeAssignmentDef Anything = new();
        public static readonly TimeAssignmentDef Work = new();
        public static readonly TimeAssignmentDef Sleep = new();
    }

    internal static class JobDefOf
    {
        public static readonly JobDef PlaceNoCostFrame = new();
        public static readonly JobDef FinishFrame = new();
    }

    internal sealed class JobDriver_PlaceNoCostFrame
    {
        public Pawn pawn = new();
        private IEnumerable<Toil> MakeNewToils() => Array.Empty<Toil>();
    }

    internal sealed class JobGiver_Work
    {
        public bool emergency;
        private bool PawnCanUseWorkGiver(Pawn pawn, WorkGiver giver) => giver.Allowed && !giver.ShouldSkip(pawn);
        public ThinkResult TryIssueJobPackage(Pawn pawn, JobIssueParams input)
        {
            pawn.EmergencyChecks++;
            if (emergency)
            {
                foreach (var giver in pawn.workSettings.WorkGiversInOrderEmergency)
                {
                    if (PawnCanUseWorkGiver(pawn, giver) && giver.OffersEmergency(pawn))
                    {
#if RW_1_0
                        pawn.mindState.lastGivenWorkType = giver;
#endif
                        return new ThinkResult(new Job());
                    }
                }
            }
            return default;
        }
    }

    internal sealed class WorkGiverDef
    {
        public JobTag tagToGive = JobTag.Work;
    }

    internal class WorkGiver
    {
        public WorkGiverDef def;
        public bool Allowed = true;
        public bool Skip;
        public int SkipCalls;
        public Func<Pawn, bool> OffersEmergency;
        public bool ShouldSkip(Pawn pawn)
        {
            SkipCalls++;
            return Skip;
        }
    }

    internal sealed class WorkGiver_Scanner : WorkGiver
    {
        public PathEndMode PathEndMode => PathEndMode.Touch;
        public bool HasJobOnThing(Pawn pawn, Frame frame, bool forced) => !forced && frame.HasJob;

        public Job JobOnThing(Pawn pawn, Frame frame, bool forced) => forced || !frame.OffersJob ? null : new Job
        {
            def = frame.OfferedDef,
            targetA = new LocalTargetInfo(frame.OfferedTarget ?? frame),
            playerForced = frame.OfferedForced
        };
    }
}
