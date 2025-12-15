#include <amxmodx>
#include <engine>
#include <fakemeta>
#include <hamsandwich>
#include <fun>
#include <reapi>

#define PLUGIN_NAME "Mini Soccer"
#define PLUGIN_VERSION "1.2.7.4"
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
new g_iGoalSize;
new g_iTrailSprite;
new g_iGlowSprite;

// CVars
new cvar_ball_speed, cvar_ball_distance, cvar_ball_return_time;

// Menu handlers
new const MENU_MAIN_ID[] = "MainMenu", 
MENU_GOALS_LIST_ID[] = "GoalListMenu", 
MENU_GOAL_UPDATE_ID[] = "GoalUpdate",
MENU_BALL_ID[] = "BallMenu";

new const PLAYERS_PER_PAGE = 7;
new g_iMenuPosition[33], g_iEditingGoal[33];

// Ball return system
new Float:g_flLastBallTouch;
new g_bBallTouch = false;

public plugin_init() {
    register_plugin(PLUGIN_NAME, PLUGIN_VERSION, PLUGIN_AUTHOR);
    
    // CVars
    cvar_ball_speed = register_cvar("football_speed", "200.0");
    cvar_ball_distance = register_cvar("football_distance", "520");
    cvar_ball_return_time = register_cvar("football_return_time", "20.0");
    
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
    register_clcmd("say /football", "CmdMainMenu", ADMIN_RCON);
    register_clcmd("say /fball", "CmdMainMenu", ADMIN_RCON);
    
    // Initialize goals array
    g_aGoals = ArrayCreate(_, 1);
    
    // Create menus
    CreateMenus();
    
    // Load data
    LoadData();
    
    set_task(1.0, "TaskCheckBallReturn", .flags = "b");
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

public CreateMenus() {
    register_menucmd(register_menuid(MENU_MAIN_ID), (1<<0|1<<1|1<<2|1<<3|1<<9), "Handle_MainMenu");
    register_menucmd(register_menuid(MENU_GOALS_LIST_ID), (1<<0|1<<1|1<<2|1<<3|1<<4|1<<5|1<<6|1<<7|1<<8|1<<9), "Handle_GoalsListMenu");
    register_menucmd(register_menuid(MENU_GOAL_UPDATE_ID), (1<<0|1<<1|1<<2|1<<3|1<<4|1<<5|1<<6|1<<7|1<<8|1<<9), "Handle_GoalUpdateMenu");
    register_menucmd(register_menuid(MENU_BALL_ID), (1<<0|1<<1|1<<2|1<<8|1<<9), "Handle_BallMenu");
    
    // // Меню управления воротами
    // g_iGoalMenu = menu_create("\rУправление воротами", "HandleGoalMenu");
    
    // menu_additem(g_iGoalMenu, "\wСдвинуть лево", "1");
    // menu_additem(g_iGoalMenu, "\wСдвинуть право", "2");
    // menu_additem(g_iGoalMenu, "\wОпустить низ", "3");
    // menu_additem(g_iGoalMenu, "\wПоднять вверх", "4");
    // menu_additem(g_iGoalMenu, "\wВращение +", "5");
    // menu_additem(g_iGoalMenu, "\wВращение -", "6");
    // menu_additem(g_iGoalMenu, "\wСохранить ворота", "7");
    // menu_additem(g_iGoalMenu, "\wУдалить ворота", "8");
    // menu_additem(g_iGoalMenu, "\wДалее", "9");
    
    // menu_setprop(g_iGoalMenu, MPROP_EXIT, MEXIT_ALL);
    
    // // Меню управления мячом
    // g_iBallMenu = menu_create("\rУправление мячом", "HandleBallMenu");
    
    // menu_additem(g_iBallMenu, "\wСохранить мяч", "1");
    // menu_additem(g_iBallMenu, "\wУдалить мяч", "2");
    // menu_additem(g_iBallMenu, "\wВернуть мяч", "3");
    
    // menu_setprop(g_iBallMenu, MPROP_EXIT, MEXIT_ALL);
}

public CmdMainMenu(id) {
    if(!(get_user_flags(id) & ADMIN_RCON)) {
        client_print(id, print_chat, "* У вас нет доступа к этой команде!");
        return PLUGIN_HANDLED;
    }
    
    Show_MainMenu(id);
    return PLUGIN_HANDLED;
}

Show_MainMenu(id) {
    new szMenu[512], iKeys = (1<<0|1<<9), 
    iLen = formatex(szMenu, charsmax(szMenu), "\rФутбол \yАдмин Меню^n^n");

    iLen += formatex(szMenu[iLen], charsmax(szMenu) - iLen, "\y1 \wУстановить ворота^n");
    
    if(!g_iBall) {
        iLen += formatex(szMenu[iLen], charsmax(szMenu) - iLen, "\y2 \wУстановить мяч^n");
        iKeys |= (1<<1);
    }
    else iLen += formatex(szMenu[iLen], charsmax(szMenu) - iLen, "\d2 Установить мяч^n");

    if(ArraySize(g_aGoals)) {
        iLen += formatex(szMenu[iLen], charsmax(szMenu) - iLen, "\y3 \wУправление воротами^n");
        iKeys |= (1<<2);
    }
    else iLen += formatex(szMenu[iLen], charsmax(szMenu) - iLen, "\d3 Управление воротами^n");

    if(ArraySize(g_aGoals)) {
        iLen += formatex(szMenu[iLen], charsmax(szMenu) - iLen, "\y4 \wУправление мячом^n");
        iKeys |= (1<<3);
    }
    else iLen += formatex(szMenu[iLen], charsmax(szMenu) - iLen, "\d4 Управление мячом^n");

    formatex(szMenu[iLen], charsmax(szMenu) - iLen, "^n\y0 \rВыход");

    return show_menu(id, iKeys, szMenu, -1, MENU_MAIN_ID);
}

public Handle_MainMenu(id, iKey) {
    switch(iKey) {
        case 0: {
            SetGoalPosition(id);
        }
        case 1: {
            SetBallSpawn(id);
        }
        case 2: {
            Show_GoalsListMenu(id, g_iMenuPosition[id] = 0);
        }
        case 3: {
            Show_BallMenu(id);
        }
        default: {
            return PLUGIN_HANDLED;
        }
    }
    return Show_MainMenu(id);
}

Show_GoalsListMenu(id, iPos) {
    if(iPos < 0) {
        return Show_MainMenu(id);
    }
    new iStart = iPos * PLAYERS_PER_PAGE;
	if(iStart > g_iGoalSize) iStart = g_iGoalSize;
	iStart = iStart - (iStart % PLAYERS_PER_PAGE);
	g_iMenuPosition[id] = iStart / PLAYERS_PER_PAGE;
	new iEnd = iStart + PLAYERS_PER_PAGE;
	if(iEnd > g_iGoalSize) iEnd = g_iGoalSize + (iPos ? 0 : 1);
	new szMenu[512], iLen, iPagesNum = (g_iGoalSize / PLAYERS_PER_PAGE + ((g_iGoalSize % PLAYERS_PER_PAGE) ? 1 : 0));
	iLen = formatex(szMenu, charsmax(szMenu), "\yВыбор ворот \w[\r%d\w|\r%d]^n^n", iPos + 1, iPagesNum);
	new iKeys = (1<<8|1<<9), b;
	for(new a = iStart; a < iEnd; a++)
	{
		iKeys |= (1<<b);
		iLen += formatex(szMenu[iLen], charsmax(szMenu) - iLen, "\y%d \wВорота №%d^n", ++b, iPos * PLAYERS_PER_PAGE + b);
	}
	for(new i = b; i < PLAYERS_PER_PAGE; i++) iLen += formatex(szMenu[iLen], charsmax(szMenu) - iLen, "^n");
	if(iEnd < g_iGoalSize)
	{
		iKeys |= (1<<7);
		formatex(szMenu[iLen], charsmax(szMenu) - iLen, "^n\y8 \rВперёд^n\y9 \rНазад^n\y0 \rВыход");
	}
	else formatex(szMenu[iLen], charsmax(szMenu) - iLen, "^n\y9 \rНазад^n\y0 \rВыход");
	return show_menu(id, iKeys, szMenu, -1, MENU_GOALS_LIST_ID);
}

public Handle_GoalsListMenu(id, iKey)
{
	switch(iKey)
	{
		case 7: {
            return Show_GoalsListMenu(id, ++g_iMenuPosition[id]);
        }
		case 8: {
            return Show_GoalsListMenu(id, --g_iMenuPosition[id]);
        
        }
        case 9: {
            return PLUGIN_HANDLED;
        }
		default:
		{
			new iTargetGoal = g_iMenuPosition[id] * PLAYERS_PER_PAGE + iKey;
			SetTargetGoal(id, iTargetGoal);
            Show_GoalUpdateMenu(id, g_iMenuPosition[id] = 0);
		}
	}
	return PLUGIN_HANDLED;
}

Show_BallMenu(id) {
    return PLUGIN_HANDLED;
}

public Handle_BallMenu(id, iKey) {
    return PLUGIN_HANDLED;
}

Show_GoalUpdateMenu(id, iPos) {
    return PLUGIN_HANDLED;
}

public Handle_GoalUpdateMenu(id, iKey) {
    return PLUGIN_HANDLED;
}

// public HandleGoalMenu(id, menu, item) {
//     // client_print(id, print_chat, "HandleGoalMenu");
//     // if(item == MENU_EXIT) {
//     //     g_iEditingGoal[id] = 0;
//     //     fn_TargetGoal(id, 0)
//     //     menu_display(id, g_iMainMenu);
//     //     client_print(id, print_chat, "HandleGoalMenu MENU_EXIT");
//     //     return PLUGIN_HANDLED;
//     // }
//     new szKey[2], access, callback;
//     menu_item_getinfo(menu, item, access, szKey, sizeof szKey - 1, "", 0, callback);
    
//     if(!g_iEditingGoal[id] || !is_valid_ent(g_iEditingGoal[id])) {
//         client_print(id, print_chat, "* Ворота не найдены!");
//         ShowGoalMenu(id);
//         return PLUGIN_HANDLED;
//     }
    
//     new Float:vOrigin[3], Float:vAngles[3];
//     entity_get_vector(g_iEditingGoal[id], EV_VEC_origin, vOrigin);
//     entity_get_vector(g_iEditingGoal[id], EV_VEC_angles, vAngles);
    
//     switch(str_to_num(szKey)) {
//         case 1: { // Сдвинуть лево
//             vOrigin[1] -= 10.0;
//             entity_set_origin(g_iEditingGoal[id], vOrigin);
//             client_print(id, print_chat, "* Ворота сдвинуты влево");
//         }
//         case 2: { // Сдвинуть право
//             vOrigin[1] += 10.0;
//             entity_set_origin(g_iEditingGoal[id], vOrigin);
//             client_print(id, print_chat, "* Ворота сдвинуты вправо");
//         }
//         case 3: { // Опустить низ
//             vOrigin[2] -= 10.0;
//             entity_set_origin(g_iEditingGoal[id], vOrigin);
//             client_print(id, print_chat, "* Ворота опущены");
//         }
//         case 4: { // Поднять вверх
//             vOrigin[2] += 10.0;
//             entity_set_origin(g_iEditingGoal[id], vOrigin);
//             client_print(id, print_chat, "* Ворота подняты");
//         }
//         case 5: { // Вращение +
//             vAngles[1] += 10.0;
//             if(vAngles[1] >= 360.0) vAngles[1] -= 360.0;
//             entity_set_vector(g_iEditingGoal[id], EV_VEC_angles, vAngles);
//             client_print(id, print_chat, "* Вращение ворот увеличено");
//         }
//         case 6: { // Вращение -
//             vAngles[1] -= 10.0;
//             if(vAngles[1] < 0.0) vAngles[1] += 360.0;
//             entity_set_vector(g_iEditingGoal[id], EV_VEC_angles, vAngles);
//             client_print(id, print_chat, "* Вращение ворот уменьшено");
//         }
//         case 7: { // Сохранить ворота
//             SaveData();
//             client_print(id, print_chat, "* Ворота сохранены!");
//         }
//         case 8: { // Удалить ворота
//             if(is_valid_ent(g_iEditingGoal[id])) {
//                 RemoveGoal(id, g_iEditingGoal[id]);
//                 client_print(id, print_chat, "* Ворота удалены!");
//                 ShowGoalMenu(id);
//             }
//         }
//         case 9: { // Далее
//             if(ArraySize(g_aGoals) > 1) {
//                 new iNextGoal = -1;
//                 for(new i = 0; i < ArraySize(g_aGoals); i++) {
//                     new iGoal = ArrayGetCell(g_aGoals, i);
//                     if(iGoal == g_iEditingGoal[id]) {
//                         if(i < ArraySize(g_aGoals) - 1) {
//                             iNextGoal = ArrayGetCell(g_aGoals, i + 1);
//                         } else {
//                             iNextGoal = ArrayGetCell(g_aGoals, 0);
//                         }
//                         break;
//                     }
//                 }
//                 if(iNextGoal != -1 && is_valid_ent(iNextGoal)) {
//                     g_iEditingGoal[id] = iNextGoal;
//                     client_print(id, print_chat, "* Переключено на следующие ворота");
//                     fn_TargetGoal(id, 1);
//                 }
//             } else {
//                 client_print(id, print_chat, "* Других ворот нет");
//             }
//         }
//     }
    
//     menu_display(id, g_iGoalMenu);
//     return PLUGIN_HANDLED;
// }

// public HandleBallMenu(id, menu, item) {
//     // client_print(id, print_chat, "HandleBallMenu");
//     // if(item == MENU_EXIT) {
//     //     menu_display(id, g_iMainMenu);
//     //     client_print(id, print_chat, "HandleBallMenu MENU_EXIT");
//     //     return PLUGIN_HANDLED;
//     // }
//     new szKey[2], access, callback;
//     menu_item_getinfo(menu, item, access, szKey, sizeof szKey - 1, "", 0, callback);
    
//     switch(str_to_num(szKey)) {
//         case 1: { // Сохранить мяч
//             if(is_valid_ent(g_iBall)) {
//                 entity_get_vector(g_iBall, EV_VEC_origin, g_vBallOrigin);
//                 SaveData();
//                 client_print(id, print_chat, "* Позиция мяча сохранена!");
//             } else {
//                 client_print(id, print_chat, "* Мяч не найден!");
//             }
//         }
//         case 2: { // Удалить мяч
//             RemoveBallFromMap();
//             client_print(id, print_chat, "* Мяч удален!");
//         }
//         case 3: { // Вернуть мяч
//             ResetBall();
//             client_print(id, print_chat, "* Мяч возвращен на позицию!");
//         }
//     }
    
//     menu_display(id, g_iBallMenu);
//     return PLUGIN_HANDLED;
// }

// public ShowGoalMenu(id) {
//     if(ArraySize(g_aGoals) == 0) {
//         client_print(id, print_chat, "* Нет созданных ворот!");
//         menu_display(id, g_iMainMenu);
//         return;
//     }
    
//     // Найти первые валидные ворота
//     g_iEditingGoal[id] = 0;
//     for(new i = 0; i < ArraySize(g_aGoals); i++) {
//         new iGoal = ArrayGetCell(g_aGoals, i);
//         if(is_valid_ent(iGoal)) {
//             g_iEditingGoal[id] = iGoal;
//             break;
//         }
//     }
    
//     if(!g_iEditingGoal[id] || !is_valid_ent(g_iEditingGoal[id])) {
//         client_print(id, print_chat, "* Нет валидных ворот!");
//         menu_display(id, g_iMainMenu);
//         return;
//     }
//     fn_TargetGoal(id, 1);
//     menu_display(id, g_iGoalMenu);
// }

// public ShowBallMenu(id) {
//     menu_display(id, g_iBallMenu);
// }

public SetGoalPosition(id) {
    new Float:vOrigin[3], Float:vAngles[3];
    entity_get_vector(id, EV_VEC_origin, vOrigin);
    entity_get_vector(id, EV_VEC_angles, vAngles);
    vOrigin[2] -= 35.0;
    vAngles[2] = 0.0;
    vAngles[0] = 0.0;
    
    g_iEditingGoal[id] = CreateGoal(id, vOrigin, vAngles);
    g_iGoalSize = ArraySize(g_aGoals);
    SaveData();
    client_print(id, print_chat, "* Ворота установлены!");
    Show_GoalUpdateMenu(id, g_iMenuPosition[id] = 0);
}

public SetBallSpawn(id) {
    new Float:vOrigin[3];
    entity_get_vector(id, EV_VEC_origin, vOrigin);
    vOrigin[2] -= 35;
    
    g_vBallOrigin = vOrigin;
    
    // Создать/обновить мяч если существует
    if(!is_valid_ent(g_iBall)) {
        CreateBall(id);
    } else {
        ResetBall();
    }
    
    SaveData();
    client_print(id, print_chat, "* Позиция мяча установлена!");
}

public RemoveBallFromMap() {
    if(is_valid_ent(g_iBall)) {
        remove_entity(g_iBall);
        g_iBall = 0;
    }
}

SetTargetGoal(id, iTargetGoal) {
    set_render(g_iEditingGoal[id], kRenderFxNone, 0, 0, 0, kRenderNormal, 0);
    if(iTargetGoal) {
        set_render(g_iEditingGoal[id] = iTargetGoal, kRenderFxGlowShell, 0, 0, 255, kRenderNormal, 0)
    } 
    else g_iEditingGoal[id] = iTargetGoal;
}

public CreateGoal(pPlayer, Float:vOrigin[3], Float:vAngles[3]) {
    new iGoal = create_entity("info_target");
    
    if(is_valid_ent(iGoal)) {
        entity_set_string(iGoal, EV_SZ_classname, GOAL_CLASSNAME);
        entity_set_int(iGoal, EV_INT_solid, SOLID_BBOX);
        entity_set_int(iGoal, EV_INT_movetype, MOVETYPE_NONE);
        entity_set_model(iGoal, GOAL_MODEL);
        entity_set_size(iGoal, Float:{-32.0, -32.0, 0.0}, Float:{32.0, 32.0, 64.0});
        if(pPlayer) {
            fm_get_aiming_position(pPlayer, vOrigin)
            entity_set_origin(iGoal, vOrigin);
        } else {
            entity_set_origin(iGoal, vOrigin);
        }
        entity_set_vector(iGoal, EV_VEC_angles, vAngles);
        
        ArrayPushCell(g_aGoals, iGoal);
        return iGoal;
    }
    
    return -1;
}

public RemoveGoal(id, iGoal) {
    if(is_valid_ent(iGoal)) {
        remove_entity(iGoal);
        
        // Удалить из массива
        for(new i = 0; i < ArraySize(g_aGoals); i++) {
            if(ArrayGetCell(g_aGoals, i) == iGoal) {
                ArrayDeleteItem(g_aGoals, i);
                break;
            }
        }
        
        // Обновить редактируемые ворота
        if(g_iEditingGoal[id] == iGoal) {
            g_iEditingGoal[id] = 0;
            if(ArraySize(g_aGoals) > 0) {
                for(new i = 0; i < ArraySize(g_aGoals); i++) {
                    new iNextGoal = ArrayGetCell(g_aGoals, i);
                    if(is_valid_ent(iNextGoal)) {
                        g_iEditingGoal[id] = iNextGoal;
                        break;
                    }
                }
            }
            fn_TargetGoal(id, 1);
        }
        
        SaveData();
    }
}

public CreateBall(pPlayer) {
    g_iBall = create_entity("info_target");
    
    if(is_valid_ent(g_iBall)) {
        entity_set_string(g_iBall, EV_SZ_classname, BALL_CLASSNAME);
        entity_set_int(g_iBall, EV_INT_solid, SOLID_BBOX);
        entity_set_int(g_iBall, EV_INT_movetype, MOVETYPE_BOUNCE);
        entity_set_model(g_iBall, BALL_MODEL);
        entity_set_size(g_iBall, Float:{-15.0, -15.0, 0.0}, Float:{15.0, 15.0, 12.0});
        if(pPlayer) {
            fm_get_aiming_position(pPlayer, g_vBallOrigin)
            entity_set_origin(g_iBall, g_vBallOrigin);
        } else {
            entity_set_origin(g_iBall, g_vBallOrigin);
        }
        entity_set_float(g_iBall, EV_FL_framerate, 1.0);
        entity_set_int(g_iBall, EV_INT_sequence, 0);
        entity_set_float(g_iBall, EV_FL_nextthink, get_gametime() + 0.05);
        g_bBallTouch = false;
    }
}

public ResetBall() {
    if(is_valid_ent(g_iBall)) {
        entity_set_vector(g_iBall, EV_VEC_velocity, Float:{0.0, 0.0, 0.0});
        entity_set_origin(g_iBall, g_vBallOrigin);
        entity_set_int(g_iBall, EV_INT_movetype, MOVETYPE_BOUNCE);
        entity_set_size(g_iBall, Float:{-15.0, -15.0, 0.0}, Float:{15.0, 15.0, 12.0});
        entity_set_int(g_iBall, EV_INT_iuser1, 0);
        g_bBallTouch = false;
    }
}

public EventRoundStart() {
    if(g_vBallOrigin[0] != 0.0 || g_vBallOrigin[1] != 0.0 || g_vBallOrigin[2] != 0.0) {
        if(is_valid_ent(g_iBall)) {
            ResetBall();
        } else {
            return;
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
    
    // Обновление времени последнего касания если мяч движется
    if(floatround(vector_length(vVelocity)) > 10) {
        g_flLastBallTouch = get_gametime();
    }
    
    // Trail effect
    static Float:flGameTime, Float:flLastThink;
    flGameTime = get_gametime();
    
    if(flLastThink < flGameTime) {
        if(floatround(vector_length(vVelocity)) > 10) {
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
        
        // Обновление времени когда мяч у игрока
        g_flLastBallTouch = get_gametime();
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
    
    g_bBallTouch = true;
    g_flLastBallTouch = get_gametime();
}

public FwdTouchPlayer(iBall, id) {
    if(is_user_bot(id)) {
        return;
    }
    
    static iOwner; iOwner = entity_get_int(iBall, EV_INT_iuser1);
    
    if(iOwner == 0) {
        entity_set_int(iBall, EV_INT_iuser1, id);
        set_user_maxspeed(id, get_pcvar_float(cvar_ball_speed));
        
        g_bBallTouch = true;
        g_flLastBallTouch = get_gametime();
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
        
        g_flLastBallTouch = get_gametime();
    }
}

public FwdTouchGoal(iBall, iGoal) {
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
    write_byte(20); // life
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
    write_byte(20); // life
    write_byte(10); // decay rate
    message_end();
}

public TaskCheckBallReturn() {
    if(!is_valid_ent(g_iBall) || g_vBallOrigin[0] == 0.0) {
        return;
    }
    
    static Float:vVelocity[3];
    entity_get_vector(g_iBall, EV_VEC_velocity, vVelocity);
    new Float:vOrigin[3];
    entity_get_vector(g_iBall, EV_VEC_origin, vOrigin);
    
    // Проверка если мяч не двигается и прошло больше времени чем cvar
    if(floatround(vector_length(vVelocity)) <= 10 && g_bBallTouch) {
        if(get_gametime() - g_flLastBallTouch >= get_pcvar_float(cvar_ball_return_time)) {
            if(vOrigin[0] != g_vBallOrigin[0] && vOrigin[1] != g_vBallOrigin[1] && vOrigin[2] != g_vBallOrigin[2])
            {
                ResetBall();
                client_print(0, print_chat, "* Мяч возвращен на позицию из-за бездействия!");
            }
        }
    }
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
                
                CreateBall(0);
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
                
                CreateGoal(0, vOrigin, vAngles);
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

public fn_TargetGoal(id, give) {

}

stock fm_get_aiming_position(pPlayer, Float:vecReturn[3]) {
	new Float:vecOrigin[3], Float:vecViewOfs[3], Float:vecAngle[3], Float:vecForward[3];
	pev(pPlayer, pev_origin, vecOrigin);
	pev(pPlayer, pev_view_ofs, vecViewOfs);
	xs_vec_add(vecOrigin, vecViewOfs, vecOrigin);
	pev(pPlayer, pev_v_angle, vecAngle);
	engfunc(EngFunc_MakeVectors, vecAngle);
	global_get(glb_v_forward, vecForward);
	xs_vec_mul_scalar(vecForward, 8192.0, vecForward);
	xs_vec_add(vecOrigin, vecForward, vecForward);
	engfunc(EngFunc_TraceLine, vecOrigin, vecForward, DONT_IGNORE_MONSTERS, pPlayer, 0);
	get_tr2(0, TR_vecEndPos, vecReturn);
}

stock xs_vec_add(const Float:vec1[], const Float:vec2[], Float:out[])
{
	out[0] = vec1[0] + vec2[0];
	out[1] = vec1[1] + vec2[1];
	out[2] = vec1[2] + vec2[2];
}

stock xs_vec_mul_scalar(const Float:vec[], Float:scalar, Float:out[])
{
	out[0] = vec[0] * scalar;
	out[1] = vec[1] * scalar;
	out[2] = vec[2] * scalar;
}

public set_render(iGoal, iRenderFx, iRed, iGreen, iBlue, iRenderMode, iRenderAmt)
{
	new Float:flRenderColor[3];
	flRenderColor[0] = float(iRed);
	flRenderColor[1] = float(iGreen);
	flRenderColor[2] = float(iBlue);
	set_pev(iGoal, pev_renderfx, iRenderFx);
	set_pev(iGoal, pev_rendercolor, flRenderColor);
	set_pev(iGoal, pev_rendermode, iRenderMode);
	set_pev(iGoal, pev_renderamt, float(iRenderAmt));
}