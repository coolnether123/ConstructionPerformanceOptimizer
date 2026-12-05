using System.IO;
using System.Linq;
using System.Text.Json;
using LudeonTK;
using Verse;

public static class TerrainCensus
{
    [DebugAction("Construction tests", allowedGameStates = AllowedGameStates.PlayingOnMap)]
    static void CountConstructionCells()
    {
        var map = Find.CurrentMap;
        var soil = DefDatabase<TerrainDef>.GetNamed("GT_SoilTilled");
        int Index(Thing t) => map.cellIndices.CellToIndex(t.Position);
        var census = new {
            tick = Find.TickManager.TicksGame, map = map.uniqueID,
            blueprints = map.listerThings.ThingsOfDef(soil.blueprintDef).Select(Index).Order().ToArray(),
            frames = map.listerThings.ThingsOfDef(soil.frameDef).Select(Index).Order().ToArray(),
            finished = map.AllCells.Where(c => c.GetTerrain(map) == soil)
                .Select(c => map.cellIndices.CellToIndex(c)).Order().ToArray()
        };
        File.WriteAllText(Path.Combine(GenFilePaths.SaveDataFolderPath, "census.json"), JsonSerializer.Serialize(census));
    }
}
