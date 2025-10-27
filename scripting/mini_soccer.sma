#include <amxmodx>
#include <engine>
#include <fakemeta>
#include <hamsandwich>
#include <fun>
#include <reapi>

#define PLUGIN_NAME "Mini Soccer"
#define PLUGIN_VERSION "1.0"
#define PLUGIN_AUTHOR "MirGame"

new const BALL_MODEL[] = "models/ball.mdl";
new const BALL_BOUNCE_SOUND[] = "ball/bounce.wav";
new const GOAL_MODEL[] = "models/goal.mdl";
new const GOAL_SPRITE[] = "sprites/laserbeam.spr";

new const BALL_CLASSNAME[] = "football_ball";
new const GOAL_CLASSNAME[] = "football_goal";

new g_iBall;
new Float:g_vBallOrigin[3];
new Array:g_aGoals;
new g_iTrailSprite;
new g_iGlowSprite;

// CVars
new cvar_ball_speed, cvar_ball_distance;

// Menu handlers
new g_iAdminMenu;

public plugin_init() {
    register_plugin(PLUGIN_NAME, PLUGIN_VERSION, PLUGIN_AUTHOR);
    
    // CVars
    cvar_ball_speed = register_cvar("football_speed", "200.0");
    cvar_ball_distance = register_cvar("football_distance", "520");
    
    // Events
    register_event("HLTV", "EventRoundStart", "a", "1=0", "2=0");
    
    // Forwards
    RegisterHam(Ham_ObjectCaps, "player", "FwdHamObjectCaps", 1);
    register_forward(FM_PlayerPreThink, "FwdPlayerPreThink");
    
    // Ball think and touch
    register_think(BALL_CLASSNAME, "FwdThinkBall");
    register_touch(BALL_CLASSNAME, "player", "FwdTouchPlayer");
    register_touch(BALL_CLASSNAME, GOAL_CLASSNAME, "FwdTouchGoal");
    
    // World entities touch
    new const szEntities[][] = {
        "worldspawn", "func_wall", "func_door", "func_door_rotating",
        "func_wall_toggle", "func_breakable", "func_pushable", "func_train",
        "func_illusionary", "func_button", "func_rot_button", "func_rotating"
    };
    
    for(new i; i < sizeof szEntities; i++) {
        register_touch(BALL_CLASSNAME, szEntities[i], "FwdTouchWorld");
    }
    
    // Commands
    register_clcmd("say /football", "CmdAdminMenu", ADMIN_RCON);
    register_clcmd("say /fball", "CmdAdminMenu", ADMIN_RCON);
    register_clcmd("say /resetball", "CmdResetBall", ADMIN_RCON);
    
    // Initialize goals array
    g_aGoals = ArrayCreate(_, 1);
    
    // Create admin menu
    CreateAdminMenu();
    
    // Load data
    LoadData();
}

public plugin_precache() {
    precache_model(BALL_MODEL);
    precache_model(GOAL_MODEL);
    precache_sound(BALL_BOUNCE_SOUND);
    
    g_iTrailSprite = precache_model(GOAL_SPRITE);
    g_iGlowSprite = precache_model("sprites/blueflare2.spr");
}

public plugin_end() {
    ArrayDestroy(g_aGoals);
}

public CreateAdminMenu() {
    g_iAdminMenu = menu_create("\rFootball \yAdmin Menu", "HandleAdminMenu");
    
    menu_additem(g_iAdminMenu, "\wSet Ball Spawn", "1");
    menu_additem(g_iAdminMenu, "\wReturn Ball", "2");
    menu_additem(g_iAdminMenu, "\wRemove Ball Spawn", "3");
    menu_additem(g_iAdminMenu, "\wRemove Ball from Map", "4");
    menu_additem(g_iAdminMenu, "\wSet Goal Position", "5");
    menu_additem(g_iAdminMenu, "\wSet Goal Rotation", "6");
    menu_additem(g_iAdminMenu, "\wRemove Goal", "7");
    menu_additem(g_iAdminMenu, "\wSave Changes", "8");
    
    menu_setprop(g_iAdminMenu, MPROP_EXIT, MEXIT_ALL);
}

public CmdAdminMenu(id) {
    if(!(get_user_flags(id) & ADMIN_RCON)) {
        client_print(id, print_chat, "* You have no access to this command!");
        return PLUGIN_HANDLED;
    }
    
    menu_display(id, g_iAdminMenu);
    return PLUGIN_HANDLED;
}

public HandleAdminMenu(id, menu, item) {
    if(item == MENU_EXIT) {
        return PLUGIN_HANDLED;
    }
    
    new szKey[2], access, callback;
    menu_item_getinfo(menu, item, access, szKey, sizeof szKey - 1, "", 0, callback);
    
    switch(str_to_num(szKey)) {
        case 1: SetBallSpawn(id);
        case 2: ResetBall();
        case 3: RemoveBallSpawn(id);
        case 4: RemoveBallFromMap(id);
        case 5: SetGoalPosition(id);
        case 6: SetGoalRotation(id);
        case 7: RemoveGoal(id);
        case 8: SaveData();
    }
    
    menu_display(id, g_iAdminMenu);
    return PLUGIN_HANDLED;
}

public SetBallSpawn(id) {
    new Float:vOrigin[3];
    entity_get_vector(id, EV_VEC_origin, vOrigin);
    
    g_vBallOrigin = vOrigin;
    
    // Create/update ball if it exists
    if(!is_valid_ent(g_iBall)) {
        CreateBall();
    } else {
        ResetBall();
    }
    
    SaveData();
    client_print(id, print_chat, "* Ball spawn position set!");
}

public ResetBall() {
    if(is_valid_ent(g_iBall)) {
        entity_set_vector(g_iBall, EV_VEC_velocity, Float:{0.0, 0.0, 0.0});
        entity_set_origin(g_iBall, g_vBallOrigin);
        entity_set_int(g_iBall, EV_INT_movetype, MOVETYPE_BOUNCE);
        entity_set_size(g_iBall, Float:{-15.0, -15.0, 0.0}, Float:{15.0, 15.0, 12.0});
        entity_set_int(g_iBall, EV_INT_iuser1, 0);
    }
}

public RemoveBallSpawn(id) {
    g_vBallOrigin[0] = g_vBallOrigin[1] = g_vBallOrigin[2] = 0.0;
    SaveData();
    client_print(id, print_chat, "* Ball spawn position removed!");
}

public RemoveBallFromMap(id) {
    if(is_valid_ent(g_iBall)) {
        remove_entity(g_iBall);
        g_iBall = 0;
    }
    client_print(id, print_chat, "* Ball removed from map!");
}

public SetGoalPosition(id) {
    new Float:vOrigin[3], Float:vAngles[3];
    entity_get_vector(id, EV_VEC_origin, vOrigin);
    entity_get_vector(id, EV_VEC_angles, vAngles);
    
    CreateGoal(vOrigin, vAngles);
    SaveData();
    client_print(id, print_chat, "* Goal position set!");
}

public SetGoalRotation(id) {
    if(ArraySize(g_aGoals) == 0) {
        client_print(id, print_chat, "* No goals found!");
        return;
    }
    
    new iGoal = ArrayGetCell(g_aGoals, ArraySize(g_aGoals) - 1);
    if(is_valid_ent(iGoal)) {
        new Float:vAngles[3];
        entity_get_vector(id, EV_VEC_angles, vAngles);
        entity_set_vector(iGoal, EV_VEC_angles, vAngles);
        
        SaveData();
        client_print(id, print_chat, "* Goal rotation updated!");
    }
}

public RemoveGoal(id) {
    if(ArraySize(g_aGoals) == 0) {
        client_print(id, print_chat, "* No goals found!");
        return;
    }
    
    new iGoal = ArrayGetCell(g_aGoals, ArraySize(g_aGoals) - 1);
    if(is_valid_ent(iGoal)) {
        remove_entity(iGoal);
        ArrayDeleteItem(g_aGoals, ArraySize(g_aGoals) - 1);
        
        SaveData();
        client_print(id, print_chat, "* Last goal removed!");
    }
}

public CmdResetBall(id) {
    if(get_user_flags(id) & ADMIN_RCON) {
        ResetBall();
    }
    return PLUGIN_HANDLED;
}

public EventRoundStart() {
    if(g_vBallOrigin[0] != 0.0 || g_vBallOrigin[1] != 0.0 || g_vBallOrigin[2] != 0.0) {
        if(!is_valid_ent(g_iBall)) {
            CreateBall();
        } else {
            ResetBall();
        }
    }
}

public FwdPlayerPreThink(id) {
    if(!is_user_alive(id)) {
        return FMRES_IGNORED;
    }
    
    if(is_valid_ent(g_iBall)) {
        static iOwner; iOwner = entity_get_int(g_iBall, EV_INT_iuser1);
        if(iOwner != id) {
            set_user_maxspeed(id, 230.0);
        }
    }
    
    return FMRES_IGNORED;
}

public FwdHamObjectCaps(id) {
    if(is_valid_ent(g_iBall) && is_user_alive(id)) {
        static iOwner; iOwner = entity_get_int(g_iBall, EV_INT_iuser1);
        
        if(iOwner == id) {
            KickBall(id);
        }
    }
}

public FwdThinkBall(iBall) {
    if(!is_valid_ent(iBall)) {
        return;
    }
    
    entity_set_float(iBall, EV_FL_nextthink, get_gametime() + 0.05);
    
    static Float:vOrigin[3], Float:vVelocity[3];
    entity_get_vector(iBall, EV_VEC_origin, vOrigin);
    entity_get_vector(iBall, EV_VEC_velocity, vVelocity);
    
    static iOwner; iOwner = entity_get_int(iBall, EV_INT_iuser1);
    static iSolid; iSolid = entity_get_int(iBall, EV_INT_solid);
    
    // Trail effect
    static Float:flGameTime, Float:flLastThink;
    flGameTime = get_gametime();
    
    if(flLastThink < flGameTime) {
        if(floatround(vector_length(vVelocity)) > 10) {
            // Trail effect code here
            message_begin(MSG_BROADCAST, SVC_TEMPENTITY);
            write_byte(TE_KILLBEAM);
            write_short(iBall);
            message_end();
            
            message_begin(MSG_BROADCAST, SVC_TEMPENTITY);
            write_byte(TE_BEAMFOLLOW);
            write_short(iBall);
            write_short(g_iTrailSprite);
            write_byte(10);
            write_byte(10);
            write_byte(0);
            write_byte(50);
            write_byte(255);
            write_byte(200);
            message_end();
        }
        flLastThink = flGameTime + 3.0;
    }
    
    if(iOwner > 0) {
        static Float:vOwnerOrigin[3];
        entity_get_vector(iOwner, EV_VEC_origin, vOwnerOrigin);
        
        static const Float:vZeroVelocity[3] = {1.0, 1.0, 0.0};
        
        if(!is_user_alive(iOwner)) {
            entity_set_int(iBall, EV_INT_iuser1, 0);
            vOwnerOrigin[2] += 5.0;
            entity_set_origin(iBall, vOwnerOrigin);
            entity_set_vector(iBall, EV_VEC_velocity, vZeroVelocity);
            return;
        }
        
        if(iSolid != SOLID_NOT) {
            entity_set_int(iBall, EV_INT_solid, SOLID_NOT);
        }
        
        static Float:vAngles[3], Float:vOffset[3];
        entity_get_vector(iOwner, EV_VEC_v_angle, vAngles);
        
        vOffset[0] = (floatcos(vAngles[1], degrees) * 55.0) + vOwnerOrigin[0];
        vOffset[1] = (floatsin(vAngles[1], degrees) * 55.0) + vOwnerOrigin[1];
        vOffset[2] = vOwnerOrigin[2] - ((entity_get_int(iOwner, EV_INT_flags) & FL_DUCKING) ? 10.0 : 30.0);
        
        entity_set_vector(iBall, EV_VEC_velocity, vZeroVelocity);
        entity_set_origin(iBall, vOffset);
    } else {
        if(iSolid != SOLID_BBOX) {
            entity_set_int(iBall, EV_INT_solid, SOLID_BBOX);
        }
        
        // Stuck detection
        static Float:flLastZ;
        if(vVelocity[2] == 0.0) {
            static iStuckCount;
            if(flLastZ > vOrigin[2]) {
                iStuckCount++;
                if(iStuckCount > 10) {
                    iStuckCount = 0;
                    ResetBall();
                }
            } else {
                iStuckCount = 0;
                if(PointContents(vOrigin) != CONTENTS_EMPTY) {
                    ResetBall();
                }
            }
            flLastZ = vOrigin[2];
        }
    }
}

public KickBall(id) {
    set_user_maxspeed(id, 230.0);
    
    static Float:vOrigin[3];
    entity_get_vector(g_iBall, EV_VEC_origin, vOrigin);
    
    if(PointContents(vOrigin) != CONTENTS_EMPTY) {
        return;
    }
    
    new Float:vVelocity[3];
    velocity_by_aim(id, get_pcvar_num(cvar_ball_distance), vVelocity);
    
    entity_set_int(g_iBall, EV_INT_solid, SOLID_BBOX);
    entity_set_size(g_iBall, Float:{-15.0, -15.0, 0.0}, Float:{15.0, 15.0, 12.0});
    entity_set_int(g_iBall, EV_INT_iuser1, 0);
    entity_set_vector(g_iBall, EV_VEC_velocity, vVelocity);
}

public FwdTouchPlayer(iBall, id) {
    if(is_user_bot(id)) {
        return;
    }
    
    static iOwner; iOwner = entity_get_int(iBall, EV_INT_iuser1);
    
    if(iOwner == 0) {
        entity_set_int(iBall, EV_INT_iuser1, id);
        set_user_maxspeed(id, get_pcvar_float(cvar_ball_speed));
    }
}

public FwdTouchWorld(iBall, iWorld) {
    static Float:vVelocity[3];
    entity_get_vector(iBall, EV_VEC_velocity, vVelocity);
    
    if(floatround(vector_length(vVelocity)) > 10) {
        vVelocity[0] *= 0.85;
        vVelocity[1] *= 0.85;
        vVelocity[2] *= 0.85;
        
        entity_set_vector(iBall, EV_VEC_velocity, vVelocity);
        emit_sound(iBall, CHAN_ITEM, BALL_BOUNCE_SOUND, 1.0, ATTN_NORM, 0, PITCH_NORM);
    }
}

public FwdTouchGoal(iBall, iGoal) {
    // Goal scored!
    GoalEffect(iGoal);
    ResetBall();
}

public GoalEffect(iGoal) {
    if(!is_valid_ent(iGoal)) {
        return;
    }
    
    static Float:vOrigin[3];
    entity_get_vector(iGoal, EV_VEC_origin, vOrigin);
    
    // Glow effect
    message_begin(MSG_BROADCAST, SVC_TEMPENTITY);
    write_byte(TE_GLOWSPRITE);
    engfunc(EngFunc_WriteCoord, vOrigin[0]);
    engfunc(EngFunc_WriteCoord, vOrigin[1]);
    engfunc(EngFunc_WriteCoord, vOrigin[2] + 50.0);
    write_short(g_iGlowSprite);
    write_byte(5); // life
    write_byte(10); // scale
    write_byte(255); // brightness
    message_end();
    
    // Light effect
    message_begin(MSG_BROADCAST, SVC_TEMPENTITY);
    write_byte(TE_DLIGHT);
    engfunc(EngFunc_WriteCoord, vOrigin[0]);
    engfunc(EngFunc_WriteCoord, vOrigin[1]);
    engfunc(EngFunc_WriteCoord, vOrigin[2] + 50.0);
    write_byte(50); // radius
    write_byte(0); // r
    write_byte(0); // g
    write_byte(255); // b
    write_byte(5); // life
    write_byte(10); // decay rate
    message_end();
}

public CreateBall() {
    if(g_vBallOrigin[0] == 0.0 && g_vBallOrigin[1] == 0.0 && g_vBallOrigin[2] == 0.0) {
        return;
    }
    
    g_iBall = create_entity("info_target");
    
    if(is_valid_ent(g_iBall)) {
        entity_set_string(g_iBall, EV_SZ_classname, BALL_CLASSNAME);
        entity_set_int(g_iBall, EV_INT_solid, SOLID_BBOX);
        entity_set_int(g_iBall, EV_INT_movetype, MOVETYPE_BOUNCE);
        entity_set_model(g_iBall, BALL_MODEL);
        entity_set_size(g_iBall, Float:{-15.0, -15.0, 0.0}, Float:{15.0, 15.0, 12.0});
        
        entity_set_float(g_iBall, EV_FL_framerate, 0.0);
        entity_set_int(g_iBall, EV_INT_sequence, 0);
        entity_set_float(g_iBall, EV_FL_nextthink, get_gametime() + 0.05);
        
        entity_set_origin(g_iBall, g_vBallOrigin);
    }
}

public CreateGoal(Float:vOrigin[3], Float:vAngles[3]) {
    new iGoal = create_entity("info_target");
    
    if(is_valid_ent(iGoal)) {
        entity_set_string(iGoal, EV_SZ_classname, GOAL_CLASSNAME);
        entity_set_int(iGoal, EV_INT_solid, SOLID_TRIGGER);
        entity_set_int(iGoal, EV_INT_movetype, MOVETYPE_NONE);
        entity_set_model(iGoal, GOAL_MODEL);
        entity_set_size(iGoal, Float:{-32.0, -32.0, 0.0}, Float:{32.0, 32.0, 64.0});
        
        entity_set_origin(iGoal, vOrigin);
        entity_set_vector(iGoal, EV_VEC_angles, vAngles);
        
        ArrayPushCell(g_aGoals, iGoal);
        
        return iGoal;
    }
    
    return -1;
}

public LoadData() {
    new szFile[128], szMap[32];
    get_mapname(szMap, 31);
    get_localinfo("amxx_datadir", szFile, 127);
    format(szFile, 127, "%s/football.ini", szFile);
    
    if(!file_exists(szFile)) {
        return;
    }
    
    new szData[256];
    new iFile = fopen(szFile, "rt");
    
    new bool:bFoundMap = false;
    
    while(!feof(iFile)) {
        fgets(iFile, szData, 255);
        trim(szData);
        
        if(!szData[0] || szData[0] == ';') {
            continue;
        }
        
        if(equal(szData, szMap)) {
            bFoundMap = true;
            continue;
        }
        
        if(bFoundMap) {
            if(contain(szData, "ball:") != -1) {
                replace(szData, 255, "ball:", "");
                
                new szX[16], szY[16], szZ[16];
                parse(szData, szX, 15, szY, 15, szZ, 15);
                
                g_vBallOrigin[0] = str_to_float(szX);
                g_vBallOrigin[1] = str_to_float(szY);
                g_vBallOrigin[2] = str_to_float(szZ);
                
                CreateBall();
            }
            else if(contain(szData, "goal:") != -1) {
                replace(szData, 255, "goal:", "");
                
                new szX[16], szY[16], szZ[16], szAngX[16], szAngY[16], szAngZ[16];
                parse(szData, szX, 15, szY, 15, szZ, 15, szAngX, 15, szAngY, 15, szAngZ, 15);
                
                new Float:vOrigin[3], Float:vAngles[3];
                vOrigin[0] = str_to_float(szX);
                vOrigin[1] = str_to_float(szY);
                vOrigin[2] = str_to_float(szZ);
                vAngles[0] = str_to_float(szAngX);
                vAngles[1] = str_to_float(szAngY);
                vAngles[2] = str_to_float(szAngZ);
                
                CreateGoal(vOrigin, vAngles);
            }
            else if(equal(szData, "end")) {
                break;
            }
        }
    }
    
    fclose(iFile);
}

public SaveData() {
    new szFile[128], szMap[32];
    get_mapname(szMap, 31);
    get_localinfo("amxx_datadir", szFile, 127);
    format(szFile, 127, "%s/football.ini", szFile);
    
    if(!file_exists(szFile)) {
        write_file(szFile, "; Football Data File");
        write_file(szFile, "; Format: mapname");
        write_file(szFile, "; ball: x y z");
        write_file(szFile, "; goal: x y z pitch yaw roll");
        write_file(szFile, "; end");
        write_file(szFile, "");
    }
    
    // Read entire file and rewrite
    new szData[256], Array:aFileLines = ArrayCreate(128);
    new iFile = fopen(szFile, "rt");
    
    new bool:bInMapSection = false;
    new bool:bMapExists = false;
    
    while(!feof(iFile)) {
        fgets(iFile, szData, 255);
        trim(szData);
        
        if(equal(szData, szMap)) {
            bInMapSection = true;
            bMapExists = true;
            ArrayPushString(aFileLines, szData);
            continue;
        }
        
        if(bInMapSection) {
            if(equal(szData, "end")) {
                bInMapSection = false;
            }
            continue;
        }
        
        ArrayPushString(aFileLines, szData);
    }
    fclose(iFile);
    
    // Rewrite file with updated data
    iFile = fopen(szFile, "wt");
    
    for(new i = 0; i < ArraySize(aFileLines); i++) {
        ArrayGetString(aFileLines, i, szData, 255);
        fprintf(iFile, "%s^n", szData);
        
        if(equal(szData, szMap)) {
            // Write ball data
            if(g_vBallOrigin[0] != 0.0 || g_vBallOrigin[1] != 0.0 || g_vBallOrigin[2] != 0.0) {
                fprintf(iFile, "ball: %f %f %f^n", 
                        g_vBallOrigin[0], g_vBallOrigin[1], g_vBallOrigin[2]);
            }
            
            // Write goals data
            for(new j = 0; j < ArraySize(g_aGoals); j++) {
                new iGoal = ArrayGetCell(g_aGoals, j);
                if(is_valid_ent(iGoal)) {
                    new Float:vOrigin[3], Float:vAngles[3];
                    entity_get_vector(iGoal, EV_VEC_origin, vOrigin);
                    entity_get_vector(iGoal, EV_VEC_angles, vAngles);
                    
                    fprintf(iFile, "goal: %f %f %f %f %f %f^n",
                            vOrigin[0], vOrigin[1], vOrigin[2],
                            vAngles[0], vAngles[1], vAngles[2]);
                }
            }
            
            fprintf(iFile, "end^n");
        }
    }
    
    // If map doesn't exist in file, add it
    if(!bMapExists) {
        fprintf(iFile, "^n%s^n", szMap);
        
        // Write ball data
        if(g_vBallOrigin[0] != 0.0 || g_vBallOrigin[1] != 0.0 || g_vBallOrigin[2] != 0.0) {
            fprintf(iFile, "ball: %f %f %f^n", 
                    g_vBallOrigin[0], g_vBallOrigin[1], g_vBallOrigin[2]);
        }
        
        // Write goals data
        for(new i = 0; i < ArraySize(g_aGoals); i++) {
            new iGoal = ArrayGetCell(g_aGoals, i);
            if(is_valid_ent(iGoal)) {
                new Float:vOrigin[3], Float:vAngles[3];
                entity_get_vector(iGoal, EV_VEC_origin, vOrigin);
                entity_get_vector(iGoal, EV_VEC_angles, vAngles);
                
                fprintf(iFile, "goal: %f %f %f %f %f %f^n",
                        vOrigin[0], vOrigin[1], vOrigin[2],
                        vAngles[0], vAngles[1], vAngles[2]);
            }
        }
        
        fprintf(iFile, "end^n");
    }
    
    fclose(iFile);
    ArrayDestroy(aFileLines);
}