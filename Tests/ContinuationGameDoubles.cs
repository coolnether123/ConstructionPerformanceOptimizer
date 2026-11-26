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
        public Harmony(string owner) { }
        public void Patch(MethodInfo original, HarmonyMethod postfix) => InstallCount++;
    }

    internal sealed class HarmonyMethod
    {
        public int priority;
        public HarmonyMethod(Type type, string name) { }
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

namespace LudeonTK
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
        public bool InBounds(Map map) => true;
        public List<Thing> GetThingList(Map map) =>
            map.Things.TryGetValue(this, out var things) ? things : Empty;
        public Danger GetDangerFor(Pawn pawn, Map map) => map.Dangers.GetValueOrDefault(this);
        private static readonly List<Thing> Empty = new List<Thing>();
    }

    internal static class GenRadial
    {
        public static readonly IntVec3[] RadialPattern = { new(0), new(1), new(-1), new(2), new(-2) };
        public static int NumCellsInRadius(float radius) => RadialPattern.Length;
    }

    internal sealed class Map
    {
        public readonly AreaManager areaManager = new();
        public readonly ListerThings listerThings = new();
        public readonly MapPawns mapPawns = new();
        public readonly Dictionary<IntVec3, List<Thing>> Things = new();
        public readonly Dictionary<IntVec3, Danger> Dangers = new();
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
        public static int HourOfDay(Pawn pawn) => pawn.Hour;
    }

    internal class Thing
    {
        public Map Map;
        public IntVec3 Position;
        public IntVec3 PositionHeld => Position;
        public ThingDef def;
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
        public readonly NeedTracker needs = new();
        public readonly RaceProperties RaceProps = new();
        public Timetable timetable = new();
        public readonly PlayerSettings playerSettings = new();
        public Job CurJob => jobs.Job;
        public bool Drafted;
        public bool InMentalState;
        public object Lord;
        public bool NeedsTending;
        public Job EmergencyJob;
        public int Hour = 12;
        public bool CanReserve(Frame frame) => frame.Reservable;
        public bool CanReach(Frame frame, PathEndMode path, Danger danger) => frame.Reachable;
    }

    internal sealed class PlayerSettings
    {
        public Area EffectiveAreaRestrictionInPawnCurrentMap;
    }

    internal sealed class RaceProperties
    {
        public float FoodLevelPercentageWantEat = 0.35f;
    }

    internal sealed class NeedTracker
    {
        public readonly Need food = new();
        public readonly Need rest = new();
        public readonly Need joy = new();
    }

    internal sealed class Need
    {
        public float CurLevel = 1f;
        public float CurLevelPercentage => CurLevel;
    }

    internal sealed class MindState
    {
        public object duty;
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
        public readonly List<WorkGiver> WorkGiversInOrderNormal = new();
    }

    internal sealed class JobDef { }

    internal sealed class JobTracker
    {
        public Job Job;
        public JobTag? Tag;
        public JobCondition EndCondition;
        public readonly List<Job> jobQueue = new();
        public int Starts;

        public void StartJob(Job next, JobCondition condition, bool cancelBusyStances, JobTag? tag)
        {
            Job = next;
            Tag = tag;
            EndCondition = condition;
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
        public WorkGiverDef workGiverDef;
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
        public Thing parent;
    }

    internal class Frame : Thing
    {
        public bool HasJob = true;
        public bool OffersJob = true;
        public JobDef OfferedDef = JobDefOf.FinishFrame;
        public Frame OfferedTarget;
        public bool OfferedForced;
    }

    internal sealed class TerrainDef { }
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
        public static readonly JobDef Rescue = new();
        public static readonly JobDef BeatFire = new();
    }

    internal static class HealthAIUtility
    {
        public static bool ShouldBeTendedNowByPlayer(Pawn pawn) => pawn.NeedsTending;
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
        public ThinkResult TryIssueJobPackage(Pawn pawn, JobIssueParams input) =>
            new ThinkResult(emergency ? pawn.EmergencyJob : null);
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
        public bool ShouldSkip(Pawn pawn) => Skip;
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
