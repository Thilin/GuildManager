local addonName, addonTable = ...
local L = (_G.GM and _G.GM.L) or _G.L or setmetatable({}, { __index = function(_, k) return k end })

---@class ChangelogView
---@field private _frame table|nil
---@field private _db table|nil
---@field private _version string
ChangelogView = {}
ChangelogView.__index = ChangelogView

local DIALOG_BACKDROP = {
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true,
    tileSize = 32,
    edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
}

local CONTAINER_BACKDROP = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true,
    tileSize = 16,
    edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

local SUB_CONTAINER_BACKDROP = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true,
    tileSize = 16,
    edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

--- Retorna o idioma ativo atual ("ptBR" ou "enUS").
local function getCurrentLocale()
    if _G.GM and _G.GM.GetLocale then
        local l = _G.GM.GetLocale()
        if l == "ptBR" or l == "enUS" then return l end
    end
    if GetLocale and GetLocale() == "ptBR" then
        return "ptBR"
    end
    return "enUS"
end

--- Dados do Changelog por versão do addon (com suporte multilíngue ptBR e enUS).
local CHANGELOG_DATA = {
    ["1.4.3"] = {
        ptBR = {
            title = "Guild Manager Forever v1.4.3",
            date = "17/12/2026",
            dateFmt = "Data da atualização: %s",
            sections = {
                {
                    category = "MASMORRA & PERFORMANCE DE COMBATE",
                    color = "|cff2ecc71",
                    items = {
                        "Algumas correções foram aplicadas para minimizar o travamento ao iniciar a luta com um chefe em uma masmorra.",
                    }
                }
            },
            disclaimerTitle = "AVISO",
            disclaimer = "Obrigado por reportar bugs e ajudar a melhorar o Guild Manager Forever!\n\nQualquer bug report ou sugestão, você pode me encontrar no Discord: |cffffd200thillin_|r",
        },
        enUS = {
            title = "Guild Manager Forever v1.4.3",
            date = "17/12/2026",
            dateFmt = "Update date: %s",
            sections = {
                {
                    category = "DUNGEON & COMBAT PERFORMANCE",
                    color = "|cff2ecc71",
                    items = {
                        "Some fixes were applied to minimize freezing when starting a boss fight in a dungeon.",
                    }
                }
            },
            disclaimerTitle = "NOTE",
            disclaimer = "Thank you for reporting bugs and helping improve Guild Manager Forever!\n\nFor bug reports or suggestions, find me on Discord: |cffffd200thillin_|r",
        }
    },
    ["1.4.0"] = {
        ptBR = {
            title = "Guild Manager Forever v1.4.0",
            date = "16/12/2026",
            dateFmt = "Data da atualização: %s",
            sections = {
                {
                    category = "DASHBOARD DE ATIVIDADES DA GUILDA (OFICIAIS & LÍDER)",
                    color = "|cffff9900",
                    items = {
                        "Nova tela de Atividades exclusiva para Oficiais e Líder, reunindo métricas de participação da guilda em abas dedicadas.",
                        "Recrutamento: Ranking ordenado dos membros ativos que mais recrutaram (exibindo apenas quem possui recrutamentos), com filtros por período (Todo o período, 30 dias e 7 dias), taxa de retenção e busca.",
                        "Uso do Addon: Registra todos os membros que utilizam o addon e verifica automaticamente quando logam; se um membro registrado entrar sem o addon, ele é marcado como DESATIVADO exibindo o último dia em que esteve ativo (com opção de verificação manual).",
                        "Masmorras em Grupo da Guilda: Identifica automaticamente grupos com 3 ou mais membros da guilda ao entrar em uma masmorra (com aviso visual e no chat), contabiliza a morte do último chefe em todas as masmorras clássicas e exclusivas do WoW Forever para todos os membros presentes, gera ranking e sincroniza entre a guilda.",
                    }
                },
                {
                    category = "BANCO DA GUILDA (SNAPSHOT & HISTÓRICOS)",
                    color = "|cffffd200",
                    items = {
                        "Nova aba Banco da Guilda disponível para todos os membros que usam o addon.",
                        "Ao fechar a janela do Banco da Guilda, o addon gera automaticamente uma foto fiel de todos os itens por slot, saldo atual, histórico de itens por aba e histórico de movimentações de dinheiro, sincronizando tudo automaticamente com a guilda.",
                    }
                },
                {
                    category = "QUESTS EM GRUPO DA GUILDA (REWARDS)",
                    color = "|cff33ccff",
                    items = {
                        "Nova aba Quests em Grupo em Rewards para acompanhar a colaboração em quests da guilda.",
                    }
                },
                {
                    category = "NOVAS CONFIGURAÇÕES",
                    color = "|cffb266ff",
                    items = {
                        "Adicionadas duas novas opções nas Configurações (desativadas por padrão): exibir no Calendário apenas membros que possuem o addon e exibir em Rewards apenas membros que possuem o addon.",
                    }
                },
                {
                    category = "DESEMPENHO & OTIMIZAÇÕES DE FPS",
                    color = "|cff2ecc71",
                    items = {
                        "Eliminadas varreduras repetitivas do roster da guilda durante mensagens do addon para personagens sem sobrenome e otimizado o carregamento inicial da lista de membros em guildas grandes, reduzindo travamentos no login e /reload.",
                        "Otimizado o Mapa-Múndi / GPS com cache de zonas por mapa, remoção de atualizações duplicadas ao trocar de mapa, debounce e pausa automática durante combate.",
                    }
                }
            },
            disclaimerTitle = "AVISO",
            disclaimer = "Obrigado por reportar bugs e ajudar a melhorar o Guild Manager Forever!\n\nQualquer bug report ou sugestão, você pode me encontrar no Discord: |cffffd200thillin_|r",
        },
        enUS = {
            title = "Guild Manager Forever v1.4.0",
            date = "16/12/2026",
            dateFmt = "Update date: %s",
            sections = {
                {
                    category = "GUILD ACTIVITY DASHBOARD (OFFICERS & LEADER)",
                    color = "|cffff9900",
                    items = {
                        "New Guild Activity screen exclusively for Officers and the Guild Leader, bringing guild participation metrics together in dedicated tabs.",
                        "Recruitment: Ranked list of active members with the most recruitments (showing only members who have recruited), with period filters (All Time, 30 Days, 7 Days), retention stats, and search.",
                        "Addon Usage: Tracks all members detected using the addon and automatically checks them on login; if a registered member logs in without the addon, they are flagged as DISABLED with the last active date (plus a manual online check button).",
                        "Guild Group Dungeons: Automatically detects guild groups (3+ guild members) upon entering a dungeon (with on-screen banner and chat alert), tracks final boss kills across all Classic and WoW Forever dungeons for every guild member present, builds a leaderboard, and syncs across the guild.",
                    }
                },
                {
                    category = "GUILD BANK (SNAPSHOT & HISTORIES)",
                    color = "|cffffd200",
                    items = {
                        "New Guild Bank tab available to all members using the addon.",
                        "Automatically captures an exact snapshot of all bank items by slot, gold balance, per-tab item history, and money history when closing the Guild Bank, syncing the snapshot automatically to the entire guild.",
                    }
                },
                {
                    category = "GUILD GROUP QUESTS (REWARDS)",
                    color = "|cff33ccff",
                    items = {
                        "New Group Quests tab in Rewards to track cooperative guild questing.",
                    }
                },
                {
                    category = "NEW SETTINGS",
                    color = "|cffb266ff",
                    items = {
                        "Added two optional settings (disabled by default): show only addon users in the Calendar and show only addon users in Rewards.",
                    }
                },
                {
                    category = "PERFORMANCE & FPS OPTIMIZATIONS",
                    color = "|cff2ecc71",
                    items = {
                        "Eliminated repetitive guild roster scans during addon network messages for single-name characters and optimized the initial guild roster scan for large guilds, reducing login and /reload stutters.",
                        "Optimized World Map / GPS with per-map zone caching, removal of duplicate map-change hooks, debouncing, and automatic combat pause.",
                    }
                }
            },
            disclaimerTitle = "NOTE",
            disclaimer = "Thank you for reporting bugs and helping improve Guild Manager Forever!\n\nFor bug reports or suggestions, find me on Discord: |cffffd200thillin_|r",
        }
    },
    ["1.3.2"] = {
        ptBR = {
            title = "Guild Manager Forever v1.3.2",
            date = "12/12/2026",
            dateFmt = "Data da atualização: %s",
            sections = {
                {
                    category = "NOTIFICAÇÕES DE GRUPOS & LFG",
                    color = "|cffff9900",
                    items = {
                        "Agora todos os membros online com o addon recebem notificação completa sempre que um novo Grupo ou Card de LFG é criado: banner clicável na tela, aviso destacado no chat, som suave e badge pulsante no minimapa.",
                    }
                },
                {
                    category = "REWARDS & ESTABILIDADE DE INTERFACE",
                    color = "|cffffd200",
                    items = {
                        "Corrigido erro crítico de inicialização em SecureScrollTemplates.lua (SetVerticalScroll) nos scrollbars de Rewards no perfil do membro e na janela de Rewards.",
                        "Corrigidos memory leaks nos caches de sincronização de Rewards, perda de Rewards ao consolidar chaves de guilda, duplo refresh em edições e proteção de foco nos EditBoxes de multiplicador.",
                        "Otimizados cache em memória do catálogo de Rewards, envio de pontos apenas por Main no bulk sync e coalescing de atualizações na Dashboard.",
                    }
                },
                {
                    category = "CORREÇÕES CRÍTICAS DE SINCRONIZAÇÃO & LOGS",
                    color = "|cff2ecc71",
                    items = {
                        "Alguns bugs de sincronização e logs corrigidos.",
                    }
                }
            },
            disclaimerTitle = "AVISO",
            disclaimer = "Obrigado por reportar bugs e ajudar a melhorar o Guild Manager Forever!\n\nQualquer bug report ou sugestão, você pode me encontrar no Discord: |cffffd200thillin_|r",
        },
        enUS = {
            title = "Guild Manager Forever v1.3.2",
            date = "12/12/2026",
            dateFmt = "Update date: %s",
            sections = {
                {
                    category = "GROUPS & LFG NOTIFICATIONS",
                    color = "|cffff9900",
                    items = {
                        "All online guild members using the addon now receive full notifications whenever a new Group or LFG Card is created: clickable on-screen toast banner, chat alert, soft sound cue, and pulsing minimap badge.",
                    }
                },
                {
                    category = "REWARDS & UI STABILITY",
                    color = "|cffffd200",
                    items = {
                        "Fixed critical startup Lua error in SecureScrollTemplates.lua (SetVerticalScroll) on Rewards scrollbars in MemberView and RewardView.",
                        "Fixed memory leaks in Rewards sync caches, preserved Rewards during guild key consolidation, eliminated double refreshes, and guarded multiplier EditBox focus when scrolling.",
                        "Added in-memory caching for the Rewards catalog, Mains-only bulk sync for member rewards, and coalesced Dashboard refreshes during P2P sync bursts.",
                    }
                },
                {
                    category = "CRITICAL SYNC & LOG FIXES",
                    color = "|cff2ecc71",
                    items = {
                        "Some Sync and log bugs fixed",
                    }
                }
            },
            disclaimerTitle = "NOTE",
            disclaimer = "Thank you for reporting bugs and helping improve Guild Manager Forever!\n\nFor bug reports or suggestions, find me on Discord: |cffffd200thillin_|r",
        }
    },
    ["1.3.0"] = {
        ptBR = {
            title = "Guild Manager Forever v1.3.0",
            date = "11/12/2026",
            dateFmt = "Data da atualização: %s",
            sections = {
                {
                    category = "SISTEMA DE REWARDS (GANHOS & DESPESAS)",
                    color = "|cffffd200",
                    items = {
                        "Nova janela de Rewards exclusiva para Líder e Oficiais, com cadastro de Ganhos e Despesas (Nome, Valor e Descrição) organizados em colunas lado a lado.",
                        "Nova Dashboard de Rewards paginada (50 Mains por página), listando exclusivamente personagens principais com colunas resumidas de ganhos, legenda inferior e totalizadores automáticos — otimizada para abrir sem travamentos.",
                        "Nova aba de Histórico de Alterações registrando quem alterou, qual membro teve o ponto modificado e o que foi alterado.",
                        "Nova aba Recompensas no perfil do membro, compartilhada automaticamente entre Main e Alts vinculados: editável apenas por Líder e Oficiais e em modo somente leitura para os demais membros.",
                        "Sincronização P2P de Rewards: catálogo, exclusões, pontos por membro e histórico são transmitidos automaticamente para toda a guilda.",
                    }
                },
                {
                    category = "FUNÇÃO (ROLE) & MINIMAPA",
                    color = "|cff33ccff",
                    items = {
                        "Popup automático de Função (Tank, Healer ou DPS) ao logar para membros que ainda não definiram sua role (também acessível via /gmrole).",
                        "Tooltip do botão do minimapa agora exibe a versão local do addon e a versão usada por cada membro conectado com cores indicativas (atualizada, mais nova ou desatualizada), com lista ordenada e sem duplicatas.",
                    }
                },
                {
                    category = "CORREÇÕES CRÍTICAS & SINCRONIZAÇÃO",
                    color = "|cff2ecc71",
                    items = {
                        "Corrigida tempestade de broadcast P2P (eco circular de pacotes DATA e envios imediatos no login e scans de profissões) causada por parâmetro invertido ao salvar membros.",
                        "Corrigida a inicialização do roster por guilda: o primeiro scan em uma guilda nova (ou 2ª guilda) não cria mais logs JOINED falsos nem apaga notas públicas e de oficial.",
                        "Corrigida corrupção de dados (aniversário, data de entrada, nota interna e função) ao alternar rapidamente entre membros no perfil.",
                        "Corrigida colisão de primeiro nome ao abrir o perfil de colegas da guilda, impedindo que as profissões deles fossem sobrescritas pelas do jogador local.",
                    }
                }
            },
            disclaimerTitle = "AVISO",
            disclaimer = "Obrigado por reportar bugs e ajudar a melhorar o Guild Manager Forever!\n\nQualquer bug report ou sugestão, você pode me encontrar no Discord: |cffffd200thillin_|r",
        },
        enUS = {
            title = "Guild Manager Forever v1.3.0",
            date = "12/11/2026",
            dateFmt = "Update date: %s",
            sections = {
                {
                    category = "REWARDS SYSTEM (GAINS & EXPENSES)",
                    color = "|cffffd200",
                    items = {
                        "New Rewards window exclusive to the Guild Leader and Officers, allowing Gains and Expenses management (Name, Value, and Description) side by side.",
                        "New paginated Rewards Dashboard (50 Mains per page) showing only main characters with summarized gain columns, bottom legend, and automatic totals — optimized to load smoothly without freezing.",
                        "New Change History tab tracking who made the change, which member was updated, and what was modified.",
                        "New Rewards tab on the Member Profile shared automatically across linked Main and Alts: editable only by the Guild Leader and Officers, and read-only for regular members.",
                        "Full P2P Rewards sync: catalog items, deletions, member multipliers, and change history are broadcast across the guild.",
                    }
                },
                {
                    category = "ROLE PROMPT & MINIMAP",
                    color = "|cff33ccff",
                    items = {
                        "Automatic Role selection popup (Tank, Healer, or DPS) on login for members who haven't set their role yet (also available via /gmrole).",
                        "Minimap button tooltip now displays your local addon version and each online member's addon version with color indicators (up to date, newer, or outdated), sorted and deduplicated.",
                    }
                },
                {
                    category = "CRITICAL FIXES & SYNC",
                    color = "|cff2ecc71",
                    items = {
                        "Fixed a P2P broadcast storm (circular DATA echoes and synchronous bursts on login and profession scans) caused by an inverted boolean when saving members.",
                        "Fixed per-guild roster initialization: the first scan of a new (or second) guild no longer creates false JOINED logs or wipes public and officer notes.",
                        "Fixed member data corruption (birthday, join date, internal note, and role) when switching between members in the profile window.",
                        "Fixed first-name collision when viewing guildmates' profiles, preventing their professions from being overwritten by the local player's skills.",
                    }
                }
            },
            disclaimerTitle = "NOTE",
            disclaimer = "Thank you for reporting bugs and helping improve Guild Manager Forever!\n\nFor bug reports or suggestions, find me on Discord: |cffffd200thillin_|r",
        }
    },
    ["1.2.6"] = {
        ptBR = {
            title = "Guild Manager Forever v1.2.6",
            date = "09/12/2026",
            dateFmt = "Data da atualização: %s",
            sections = {
                {
                    category = "GRUPOS & PROCURANDO GRUPO (LFG)",
                    color = "|cffff9900",
                    items = {
                        "Sincronização de Grupos corrigida.",
                        "Usabilidade e controles: edição e renovação de cards LFG, indicador Online/Offline nos cards LFG e grupos, e popups de confirmação ao entrar em party/raide (para remover cards LFG ativos ou adicionar colegas ao grupo do addon).",
                        "Permissões e correções: edição de grupos restrita exclusivamente ao líder atual do grupo; corrigidos edição do Tipo de grupo, convite no WoW para jogadores com sobrenome e colisão de nomes iguais.",
                    }
                },
                {
                    category = "MEMBROS & RECRUTAMENTO",
                    color = "|cff9b59b6",
                    items = {
                        "Suporte a troca de nome de personagem: personagens renomeados agora sobrescrevem automaticamente o nome anterior e atualizam referências de Alts e Recrutador.",
                        "Atualização de data de entrada em retornos: membros que retornam à guilda sempre têm a data de entrada atualizada para a data atual do retorno.",
                        "Recrutador atual preciso: corrigido o rastreamento de convites (incluindo recrutadores com sobrenome e ordenação do Log de Eventos da Guilda da Blizzard) para que membros re-recrutados mostrem sempre o recrutador real atual.",
                    }
                },
                {
                    category = "CONFIGURAÇÕES",
                    color = "|cff1abc9c",
                    items = {
                        "Persistência confiável: corrigido o problema que fazia configurações salvas se perderem no login ou /reload ou serem resetadas à força (log de sync no chat, pinos no minimapa/mapa mundial, dias de promoção por cargo), com migração automática das configurações anteriores.",
                    }
                },
                {
                    category = "PERFORMANCE & ESTABILIDADE",
                    color = "|cff2ecc71",
                    items = {
                        "Impedido o acúmulo de hooks no MemberController entre telas de loading.",
                        "Intervalo (throttle) do scanRoster aumentado para 15s com pausa em combate e consolidação automática de partições duplicadas de guilda entre reinos/clusters.",
                        "Corrigidos erros de scroll (SecureScrollTemplates) nas telas de Auditoria, Agenda, Profissões e Menções, além de pools reutilizáveis de frames nas listas de Grupos e LFG.",
                    }
                }
            },
            disclaimerTitle = "AVISO",
            disclaimer = "Obrigado por reportar bugs e ajudar a melhorar o Guild Manager Forever!\n\nQualquer bug report ou sugestão, você pode me encontrar no Discord: |cffffd200thillin_|r",
        },
        enUS = {
            title = "Guild Manager Forever v1.2.6",
            date = "12/09/2026",
            dateFmt = "Update date: %s",
            sections = {
                {
                    category = "GROUPS & LOOKING FOR GROUP (LFG)",
                    color = "|cffff9900",
                    items = {
                        "Group Sync was fixed.",
                        "Usability & controls: edit/renew LFG cards, Online/Offline indicators on LFG cards and groups, and confirmation popups when joining an in-game party/raid (to remove active LFG cards or add guildmates to your addon group).",
                        "Permissions & fixes: group editing restricted strictly to the current group leader; fixed editing Group Type, inviting players with surnames in WoW, and first-name collision bugs.",
                    }
                },
                {
                    category = "MEMBERS & RECRUITMENT",
                    color = "|cff9b59b6",
                    items = {
                        "Character rename support: renamed characters now automatically overwrite their previous name and update Alt and Recruiter references.",
                        "Rejoin date update: returning members always have their join date updated to the current return date.",
                        "Accurate current recruiter: fixed invite tracking (including recruiters with surnames and Blizzard Guild Event Log ordering) so re-recruited members always show their actual current recruiter.",
                    }
                },
                {
                    category = "SETTINGS",
                    color = "|cff1abc9c",
                    items = {
                        "Reliable persistence: fixed settings being lost on cold login / /reload or forcefully reset (sync chat log, minimap/world map pins, rank promotion days), with automatic migration of previously saved settings.",
                    }
                },
                {
                    category = "PERFORMANCE & STABILITY",
                    color = "|cff2ecc71",
                    items = {
                        "Prevented MemberController hooks from stacking across loading screens.",
                        "Increased scanRoster throttle to 15s with combat deferral and added automatic consolidation for duplicate realm/cluster guild partitions.",
                        "Fixed SecureScrollTemplates scroll errors in Audit, Agenda, Professions, and Mentions views, and added reusable frame pools for Groups and LFG lists.",
                    }
                }
            },
            disclaimerTitle = "NOTE",
            disclaimer = "Thank you for reporting bugs and helping improve Guild Manager Forever!\n\nFor bug reports or suggestions, find me on Discord: |cffffd200thillin_|r",
        }
    },
    ["1.2.5"] = {
        ptBR = {
            title = "Guild Manager Forever v1.2.5",
            date = "23/11/2026",
            dateFmt = "Data da atualização: %s",
            sections = {
                {
                    category = "AUDITORIA & PERMISSÕES",
                    color = "|cffffd200",
                    items = {
                        "Nova ordenação na tela de Auditoria clicando nos cabeçalhos: Nível, Função, Cargo, Online/Offline, Data de Entrada, Recrutador, Aniversário e Personagem.",
                        "Tela de Logs agora é restrita exclusivamente a Oficiais e Líder da Guilda.",
                        "Vínculo e gerenciamento de Alts restrito a Oficiais e Líder da Guilda, com aviso explicativo ao passar o mouse para os demais membros.",
                    }
                },
                {
                    category = "MAPA MUNDIAL",
                    color = "|cff33ccff",
                    items = {
                        "Nova opção nas Configurações para desativar completamente os pins de membros no Mapa Mundial (com recarregamento opcional via /reload), sem alterar o Minimapa.",
                        "Tamanho dos pins de membros no Mapa Mundial padronizado em 40% e interface simplificada (removidos os botões Guild, Members e Escanear Mapa).",
                        "Janela 'Membros na Região' agora pode ser movida livremente pela tela e volta à posição padrão ao reabrir o mapa.",
                    }
                },
                {
                    category = "PERFORMANCE & CORREÇÕES",
                    color = "|cff2ecc71",
                    items = {
                        "Corrigidos picos elevados de CPU e memória ao fim de lutas contra chefes em todas as masmorras e raides (otimização da sincronização P2P, cache de receitas e escalonamento pós-combate).",
                        "Corrigido problema de chave da guilda que causava perda de datas de entrada e vínculos de Alts, com mesclagem automática dos dados.",
                        "Corrigido erro de interface (Lua) ao passar o mouse sobre os botões da janela de gerenciamento de Alts.",
                    }
                }
            },
            disclaimerTitle = "AVISO",
            disclaimer = "Obrigado por reportar bugs e ajudar a melhorar o Guild Manager Forever!\n\nQualquer bug report ou sugestão, você pode me encontrar no Discord: |cffffd200thillin_|r",
        },
        enUS = {
            title = "Guild Manager Forever v1.2.5",
            date = "11/23/2026",
            dateFmt = "Update date: %s",
            sections = {
                {
                    category = "AUDIT & PERMISSIONS",
                    color = "|cffffd200",
                    items = {
                        "Added column sorting in the Audit screen by clicking headers: Level, Role, Rank, Online/Offline, Join Date, Recruiter, Birthday, and Character.",
                        "Logs screen is now restricted exclusively to Guild Officers and the Guild Leader.",
                        "Alt linking and management is now restricted to Officers and the Guild Leader, with an explanatory tooltip for non-officer members.",
                    }
                },
                {
                    category = "WORLD MAP",
                    color = "|cff33ccff",
                    items = {
                        "Added a Settings option to completely disable World Map member pins (with optional /reload confirmation) without affecting Minimap pins.",
                        "World Map member pin size is now fixed at 40% and the map UI was streamlined (removed Guild, Members, and Scan Map buttons).",
                        "The 'Members in Region' panel is now freely movable while open and resets to its default position whenever the map is reopened.",
                    }
                },
                {
                    category = "PERFORMANCE & BUG FIXES",
                    color = "|cff2ecc71",
                    items = {
                        "Fixed severe CPU and memory spikes after boss fights across all dungeons and raids (paced P2P sync paused inside instances, recipe lookup caching, and staggered post-combat scans).",
                        "Fixed a guild database key split issue that caused join dates and Alt links to reset, adding automatic lossless data merge.",
                        "Fixed a Lua tooltip error when hovering over buttons in the Alt Manager window.",
                    }
                }
            },
            disclaimerTitle = "NOTE",
            disclaimer = "Thank you for reporting bugs and helping improve Guild Manager Forever!\n\nFor bug reports or suggestions, find me on Discord: |cffffd200thillin_|r",
        }
    },
    ["1.2.4"] = {
        ptBR = {
            title = "Guild Manager Forever v1.2.4",
            date = "18/11/2026",
            dateFmt = "Data da atualização: %s",
            sections = {
                {
                    category = "PEDIDOS DE CRIAÇÃO (CRAFTING)",
                    color = "|cffff9900",
                    items = {
                        "Desativação temporária da aba e atalhos de Pedidos de Criação enquanto a funcionalidade passa por reformulações e melhorias.",
                        "Os dados e estruturas do sistema permanecem preservados para o futuro relançamento.",
                    }
                },
                {
                    category = "TRADUÇÕES & LOCALIZAÇÃO",
                    color = "|cff33ccff",
                    items = {
                        "Corrigido algumas traduções para o inglês (enUS) e português (ptBR).",
                    }
                },
                {
                    category = "SINCRONIZAÇÃO DE GRUPOS & LFG",
                    color = "|cff2ecc71",
                    items = {
                        "Ajuste no período de sincronia de cards de LFG e de Grupos.",
                    }
                }
            },
            disclaimerTitle = "DISCLAIMER",
            disclaimer = "A funcionalidade de pedidos de criação foi desativada e voltará em um futuro breve reformulada. Novas funcionalidades interessantes virão na próxima semana, fique ligado e obrigado por usar o addon.\n\nQualquer bug report ou sugestão, você pode me encontrar no meu Discord: |cffffd200thillin_|r",
        },
        enUS = {
            title = "Guild Manager Forever v1.2.4",
            date = "11/18/2026",
            dateFmt = "Update date: %s",
            sections = {
                {
                    category = "CRAFTING & ORDERS",
                    color = "|cffff9900",
                    items = {
                        "Temporary deactivation of the Crafting & Orders tab and menu shortcuts while the feature undergoes improvements and redesign.",
                        "Internal data and system structures remain safely preserved for the upcoming relaunch.",
                    }
                },
                {
                    category = "TRANSLATIONS & LOCALIZATION",
                    color = "|cff33ccff",
                    items = {
                        "Fixed some translations for English (enUS) and Portuguese (ptBR).",
                    }
                },
                {
                    category = "GROUPS & LFG SYNCHRONIZATION",
                    color = "|cff2ecc71",
                    items = {
                        "Adjustment in synchronization period for LFG cards and Groups.",
                    }
                }
            },
            disclaimerTitle = "DISCLAIMER",
            disclaimer = "The crafting orders feature has been temporarily disabled and will return redesigned in the near future. Exciting new features are coming next week, stay tuned and thank you for using the addon.\n\nFor any bug reports or suggestions, you can find me on Discord: |cffffd200thillin_|r",
        }
    },
    ["1.2"] = {
        ptBR = {
            title = "Guild Manager Forever v1.2",
            date = "12/11/2026",
            dateFmt = "Data da atualização: %s",
            sections = {
                {
                    category = "GRUPOS & PROCURANDO GRUPO (LFG)",
                    color = "|cffffd200",
                    items = {
                        "Uma remodelação da tela de Grupos.",
                        "Todos podem criar grupos e criar cards de Procurando Grupo.",
                    }
                },
                {
                    category = "CORREÇÕES & ESTABILIDADE",
                    color = "|cff33ccff",
                    items = {
                        "Correção para casos de 'Nenhum jogador de nome encontrado' ou limite de mensagens enviadas.",
                        "Correção de ícones da barra lateral.",
                        "Correção em que o chat desaparecia rapidamente em alguns casos.",
                        "Correção de erro de interface (Lua) na rolagem de estatísticas da tela de Auditoria.",
                    }
                },
                {
                    category = "INTERFACE & MEMBROS",
                    color = "|cff2ecc71",
                    items = {
                        "Padronização de tamanho de telas.",
                        "Agora ao vincular alts, todos os personagens vinculados mostram a relação na janela de alts.",
                    }
                }
            }
        },
        enUS = {
            title = "Guild Manager Forever v1.2",
            date = "11/12/2026",
            dateFmt = "Update date: %s",
            sections = {
                {
                    category = "GROUPS & LOOKING FOR GROUP (LFG)",
                    color = "|cffffd200",
                    items = {
                        "A complete redesign of the Groups screen.",
                        "All guild members can create groups and post Looking for Group (LFG) cards.",
                    }
                },
                {
                    category = "FIXES & STABILITY",
                    color = "|cff33ccff",
                    items = {
                        "Fix for 'No player named found' or message rate limit issues.",
                        "Fix of side navigation bar icons across all screens.",
                        "Fix where chat messages were disappearing rapidly in some cases.",
                        "Fix for Lua script error on the statistics scroll bar in the Audit window.",
                    }
                },
                {
                    category = "INTERFACE & MEMBERS",
                    color = "|cff2ecc71",
                    items = {
                        "Standardization of window sizes across all screens.",
                        "When linking alts, all linked characters now show their full relationship in the alts window.",
                    }
                }
            }
        }
    },
    ["1.0"] = {
        ptBR = {
            title = "Guild Manager Forever v1.0",
            date = "11/11/2026",
            dateFmt = "Data da atualização: %s",
            sections = {
                {
                    category = "LANÇAMENTO",
                    color = "|cffffd200",
                    items = {
                        "Versão inicial do Guild Manager Forever para Classic Beta.",
                    }
                }
            }
        },
        enUS = {
            title = "Guild Manager Forever v1.0",
            date = "11/11/2026",
            dateFmt = "Update date: %s",
            sections = {
                {
                    category = "RELEASE",
                    color = "|cffffd200",
                    items = {
                        "Initial release of Guild Manager Forever for Classic Beta.",
                    }
                }
            }
        }
    }
}

--- Obtém a versão atual do addon a partir do .toc ou fallback.
---@return string
local function getAddonVersion()
    local ver = nil
    if C_AddOns and C_AddOns.GetAddOnMetadata then
        ver = C_AddOns.GetAddOnMetadata(addonName or "GuildManagerForever", "Version")
    elseif GetAddOnMetadata then
        ver = GetAddOnMetadata(addonName or "GuildManagerForever", "Version")
    end
    if not ver or ver == "" or ver:find("@") then
        ver = "1.4.3"
    end
    return ver:match("^%s*(.-)%s*$") or "1.4.3"
end

--- Construtor da View do Changelog.
---@return ChangelogView
function ChangelogView:new()
    local instance = setmetatable({}, self)
    instance._frame = nil
    instance._db = nil
    instance._version = getAddonVersion()
    instance._populatedVersion = nil
    instance._populatedLocale = nil
    instance._banner = nil
    instance._bannerTitle = nil
    instance._bannerDate = nil
    instance._sectionPool = {}
    instance._disclaimerTitle = nil
    instance._disclaimerBox = nil
    instance._disclaimerText = nil
    -- Lazy UI: createUI() só é executado na primeira abertura de show()
    return instance
end

function ChangelogView:getFrame()
    return self._frame
end

function ChangelogView:isShown()
    return self._frame and self._frame:IsShown()
end

--- Cria os elementos visuais da janela de Changelog.
function ChangelogView:createUI()
    if self._frame then return end

    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local frame = CreateFrame("Frame", "GuildManagerChangelogFrame", UIParent, template)
    frame:SetSize(520, 500)
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(f) f:StartMoving() end)
    frame:SetScript("OnDragStop", function(f) f:StopMovingOrSizing() end)
    frame:Hide()
    self._frame = frame

    if tinsert and UISpecialFrames then
        tinsert(UISpecialFrames, "GuildManagerChangelogFrame")
    end

    -- Fundo sólido e moldura temática
    local solidBg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    solidBg:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -8)
    solidBg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -8, 8)
    solidBg:SetColorTexture(0.04, 0.03, 0.02, 1.0)

    if frame.SetBackdrop then
        frame:SetBackdrop(DIALOG_BACKDROP)
        frame:SetBackdropColor(0.05, 0.035, 0.015, 0.98)
        frame:SetBackdropBorderColor(1.0, 0.68, 0.22, 1.0)
    end

    -- Botão Fechar ("X")
    local closeBtn = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -4)
    closeBtn:SetSize(28, 28)
    closeBtn:SetScript("OnClick", function() frame:Hide() end)

    -- Botão Discord Contato / Bugs / Feedback
    local discordBtn = CreateFrame("Button", nil, frame, template)
    discordBtn:SetSize(125, 20)
    discordBtn:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)
    if discordBtn.SetBackdrop then
        discordBtn:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = false, tileSize = 0, edgeSize = 10,
            insets = { left = 2, right = 2, top = 2, bottom = 2 }
        })
        discordBtn:SetBackdropColor(0.08, 0.08, 0.14, 0.90)
        discordBtn:SetBackdropBorderColor(0.35, 0.40, 0.95, 0.75)
    end
    local discText = discordBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    discText:SetPoint("CENTER", discordBtn, "CENTER", 0, 0)
    discText:SetText("|cff5865f2Discord:|r |cffffffffthillin_|r")

    discordBtn:SetScript("OnEnter", function(btn)
        if btn.SetBackdropBorderColor then
            btn:SetBackdropBorderColor(0.55, 0.65, 1.0, 1.0)
            btn:SetBackdropColor(0.12, 0.12, 0.22, 0.95)
        end
        GameTooltip:SetOwner(btn, "ANCHOR_TOP")
        GameTooltip:AddLine("|cff5865f2Discord:|r |cffffffffthillin_|r")
        GameTooltip:AddLine("Contato direto para dúvidas, sugestões, bugs e feedback.", 0.9, 0.9, 0.9, true)
        GameTooltip:AddLine("|cffffd200Clique para copiar no chat.|r", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    discordBtn:SetScript("OnLeave", function(btn)
        if btn.SetBackdropBorderColor then
            btn:SetBackdropBorderColor(0.35, 0.40, 0.95, 0.75)
            btn:SetBackdropColor(0.08, 0.08, 0.14, 0.90)
        end
        GameTooltip:Hide()
    end)
    discordBtn:SetScript("OnClick", function()
        if ChatFrame_OpenChat then
            ChatFrame_OpenChat("thillin_")
        end
        print("|cff5865f2[GuildManager]|r Discord para contato, bugs e feedback: |cffffffffthillin_|r (Copiado para o chat!)")
    end)

    -- Ícone do Cabeçalho
    local icon = frame:CreateTexture(nil, "ARTWORK")
    icon:SetSize(28, 28)
    icon:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -14)
    icon:SetTexture("Interface\\Icons\\INV_Misc_Book_07")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    -- Título da Janela
    local titleText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    titleText:SetPoint("LEFT", icon, "RIGHT", 10, 0)
    titleText:SetText("FIX & UPDATES")
    self._titleText = titleText

    -- Divisória do Cabeçalho
    local headerSep = frame:CreateTexture(nil, "ARTWORK")
    headerSep:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -46)
    headerSep:SetPoint("RIGHT", frame, "RIGHT", -14, 0)
    headerSep:SetHeight(1)
    headerSep:SetColorTexture(0.58, 0.37, 0.11, 0.90)

    -- Inset do Conteúdo do Changelog
    local contentInset = CreateFrame("Frame", nil, frame, template)
    contentInset:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -52)
    contentInset:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -14, 60)
    if contentInset.SetBackdrop then
        contentInset:SetBackdrop(CONTAINER_BACKDROP)
        contentInset:SetBackdropColor(0.035, 0.022, 0.010, 0.90)
        contentInset:SetBackdropBorderColor(0.60, 0.42, 0.15, 0.85)
    end

    -- ScrollFrame do Changelog
    local scrollFrame = CreateFrame("ScrollFrame", "GuildManagerChangelogScrollFrame", contentInset, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", contentInset, "TOPLEFT", 8, -8)
    scrollFrame:SetPoint("BOTTOMRIGHT", contentInset, "BOTTOMRIGHT", -26, 8)
    scrollFrame:EnableMouseWheel(true)
    scrollFrame:SetScript("OnMouseWheel", function(sf, delta)
        local cur = sf:GetVerticalScroll()
        local maxScroll = math.max(0, (self._scrollChild:GetHeight() or 0) - sf:GetHeight())
        sf:SetVerticalScroll(math.max(0, math.min(maxScroll, cur - (delta * 24))))
    end)
    self._scrollFrame = scrollFrame

    local scrollChild = CreateFrame("Frame", nil, scrollFrame)
    scrollChild:SetSize(450, 10)
    scrollFrame:SetScrollChild(scrollChild)
    self._scrollChild = scrollChild

    -- Rodapé
    local footerSep = frame:CreateTexture(nil, "ARTWORK")
    footerSep:SetPoint("TOPLEFT", contentInset, "BOTTOMLEFT", 0, -8)
    footerSep:SetPoint("RIGHT", frame, "RIGHT", -14, 0)
    footerSep:SetHeight(1)
    footerSep:SetColorTexture(0.58, 0.37, 0.11, 0.90)

    local helpText = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    helpText:SetPoint("TOPLEFT", footerSep, "BOTTOMLEFT", 4, -8)
    self._helpText = helpText

    -- Botão "Entendi! / Fechar"
    local okBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    okBtn:SetSize(120, 26)
    okBtn:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -16, 14)
    okBtn:SetScript("OnClick", function()
        frame:Hide()
    end)
    self._okBtn = okBtn

    self:updateLocale()
    self:populateChangelog(self._version)
end

--- Atualiza os textos de rodapé e botões conforme o idioma ativo.
function ChangelogView:updateLocale()
    if not self._frame then return end
    local isEn = (getCurrentLocale() == "enUS")
    if self._helpText then
        self._helpText:SetText(isEn
            and "|cff888888This window opens once per update.\nCommand: |cffffd200/gm changelog|r|r"
            or "|cff888888Esta janela abre uma única vez por atualização.\nComando: |cffffd200/gm changelog|r|r")
    end
    if self._okBtn then
        self._okBtn:SetText(isEn and "Got it!" or "Entendi!")
    end
    if self:isShown() then
        self:populateChangelog(self._populatedVersion or self._version)
    end
end

--- Preenche o conteúdo do Changelog para a versão indicada (com guarda de estado e pool reutilizável).
---@param version string|nil
function ChangelogView:populateChangelog(version)
    if not self._scrollChild then return end

    local targetVersion = version or self._version or "1.4.3"
    local locale = getCurrentLocale()

    -- Fast-path: evita reconstrução se versão e idioma não mudaram
    if self._populatedVersion == targetVersion and self._populatedLocale == locale then
        return
    end

    local verData = CHANGELOG_DATA[targetVersion] or CHANGELOG_DATA["1.4.3"] or CHANGELOG_DATA["1.4.0"] or CHANGELOG_DATA["1.3.2"] or CHANGELOG_DATA["1.3.0"] or CHANGELOG_DATA["1.2.6"] or CHANGELOG_DATA["1.2.5"] or CHANGELOG_DATA["1.2.4"] or CHANGELOG_DATA["1.2"]
    local data = (verData and verData[locale]) or (verData and verData.ptBR) or verData
    if not data then return end

    local yOffset = 4
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil

    -- Banner de introdução da versão (criado uma única vez e reutilizado)
    if not self._banner then
        local banner = CreateFrame("Frame", nil, self._scrollChild, template)
        banner:SetSize(446, 38)
        if banner.SetBackdrop then
            banner:SetBackdrop(SUB_CONTAINER_BACKDROP)
            banner:SetBackdropColor(0.12, 0.08, 0.03, 0.95)
            banner:SetBackdropBorderColor(0.60, 0.42, 0.15, 0.90)
        end

        local bTitle = banner:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        bTitle:SetPoint("TOPLEFT", banner, "TOPLEFT", 10, -8)

        local bDate = banner:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        bDate:SetPoint("BOTTOMLEFT", banner, "BOTTOMLEFT", 10, 6)

        self._banner = banner
        self._bannerTitle = bTitle
        self._bannerDate = bDate
    end

    self._banner:ClearAllPoints()
    self._banner:SetPoint("TOPLEFT", self._scrollChild, "TOPLEFT", 2, -yOffset)
    self._bannerTitle:SetText(string.format("|cffffd200%s|r", data.title or ("Guild Manager v" .. targetVersion)))
    local dateFmt = data.dateFmt or (locale == "enUS" and "Update date: %s" or "Data da atualização: %s")
    self._bannerDate:SetText(string.format("|cffaaaaaa" .. dateFmt .. "|r", data.date or "Recente"))
    self._banner:Show()
    yOffset = yOffset + 44

    -- Seções do Changelog (pool reutilizável de títulos, caixas e bullets)
    if not self._sectionPool then
        self._sectionPool = {}
    end

    local usedSections = 0
    for sIdx, section in ipairs(data.sections or {}) do
        usedSections = sIdx
        local poolEntry = self._sectionPool[sIdx]
        if not poolEntry then
            local sTitle = self._scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            local box = CreateFrame("Frame", nil, self._scrollChild, template)
            box:SetSize(446, 30)
            if box.SetBackdrop then
                box:SetBackdrop(SUB_CONTAINER_BACKDROP)
                box:SetBackdropColor(0.04, 0.025, 0.01, 0.85)
                box:SetBackdropBorderColor(0.50, 0.35, 0.15, 0.80)
            end
            poolEntry = {
                title = sTitle,
                box = box,
                bullets = {},
            }
            self._sectionPool[sIdx] = poolEntry
        end

        -- Título da Seção
        local sTitle = poolEntry.title
        sTitle:ClearAllPoints()
        sTitle:SetPoint("TOPLEFT", self._scrollChild, "TOPLEFT", 6, -yOffset)
        sTitle:SetText(string.format("%s▶ %s|r", section.color or "|cffffd200", section.category))
        sTitle:Show()
        yOffset = yOffset + 20

        -- Container dos Itens
        local box = poolEntry.box
        box:ClearAllPoints()
        box:SetPoint("TOPLEFT", self._scrollChild, "TOPLEFT", 2, -yOffset)
        box:SetWidth(446)
        box:Show()

        local currentY = -8
        local usedBullets = 0
        for iIdx, itemText in ipairs(section.items or {}) do
            usedBullets = iIdx
            local bullet = poolEntry.bullets[iIdx]
            if not bullet then
                bullet = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                bullet:SetJustifyH("LEFT")
                bullet:SetWordWrap(true)
                poolEntry.bullets[iIdx] = bullet
            end
            bullet:ClearAllPoints()
            bullet:SetPoint("TOPLEFT", box, "TOPLEFT", 10, currentY)
            bullet:SetPoint("RIGHT", box, "RIGHT", -10, 0)
            bullet:SetText(string.format("|cffffd200•|r  |cffffffff%s|r", itemText))
            bullet:Show()
            local strHeight = bullet:GetStringHeight()
            if not strHeight or strHeight < 14 then strHeight = 14 end
            currentY = currentY - (strHeight + 6)
        end

        for iIdx = usedBullets + 1, #poolEntry.bullets do
            poolEntry.bullets[iIdx]:Hide()
        end

        local finalBoxHeight = math.abs(currentY) + 6
        box:SetHeight(finalBoxHeight)
        yOffset = yOffset + finalBoxHeight + 10
    end

    for sIdx = usedSections + 1, #self._sectionPool do
        local poolEntry = self._sectionPool[sIdx]
        if poolEntry then
            poolEntry.title:Hide()
            poolEntry.box:Hide()
        end
    end

    -- Disclaimer (criado sob demanda uma única vez e reutilizado/ocultado conforme a versão)
    if data.disclaimer then
        if not self._disclaimerBox then
            local dTitle = self._scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            local dBox = CreateFrame("Frame", nil, self._scrollChild, template)
            dBox:SetSize(446, 30)
            if dBox.SetBackdrop then
                dBox:SetBackdrop(SUB_CONTAINER_BACKDROP)
                dBox:SetBackdropColor(0.06, 0.035, 0.015, 0.90)
                dBox:SetBackdropBorderColor(0.85, 0.55, 0.15, 0.85)
            end
            local dText = dBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            dText:SetPoint("TOPLEFT", dBox, "TOPLEFT", 10, -8)
            dText:SetPoint("RIGHT", dBox, "RIGHT", -10, 0)
            dText:SetJustifyH("LEFT")
            dText:SetWordWrap(true)

            self._disclaimerTitle = dTitle
            self._disclaimerBox = dBox
            self._disclaimerText = dText
        end

        local dCategory = data.disclaimerTitle or "DISCLAIMER"
        self._disclaimerTitle:ClearAllPoints()
        self._disclaimerTitle:SetPoint("TOPLEFT", self._scrollChild, "TOPLEFT", 6, -yOffset)
        self._disclaimerTitle:SetText(string.format("|cffff9900▶ %s|r", dCategory))
        self._disclaimerTitle:Show()
        yOffset = yOffset + 20

        self._disclaimerBox:ClearAllPoints()
        self._disclaimerBox:SetPoint("TOPLEFT", self._scrollChild, "TOPLEFT", 2, -yOffset)
        self._disclaimerBox:SetWidth(446)
        self._disclaimerText:SetText(string.format("|cffffffff%s|r", data.disclaimer))
        self._disclaimerBox:Show()

        local strHeight = self._disclaimerText:GetStringHeight()
        if not strHeight or strHeight < 14 then strHeight = 14 end
        local finalBoxHeight = strHeight + 16
        self._disclaimerBox:SetHeight(finalBoxHeight)
        yOffset = yOffset + finalBoxHeight + 10
    elseif self._disclaimerBox then
        self._disclaimerTitle:Hide()
        self._disclaimerBox:Hide()
    end

    self._scrollChild:SetHeight(math.max(yOffset + 10, 10))
    if self._scrollFrame then
        if self._scrollFrame.UpdateScrollChildRect then
            self._scrollFrame:UpdateScrollChildRect()
        end
        if self._scrollFrame.SetVerticalScroll then
            self._scrollFrame:SetVerticalScroll(0)
        end
    end

    self._populatedVersion = targetVersion
    self._populatedLocale = locale
end

--- Exibe a janela de Changelog.
---@param version string|nil
function ChangelogView:show(version)
    if not self._frame then
        self:createUI()
    end
    self:updateLocale()
    self:populateChangelog(version or self._version)
    self._frame:Show()
end

--- Oculta a janela de Changelog.
function ChangelogView:hide()
    if self._frame then
        self._frame:Hide()
    end
end

--- Verifica no login se a versão atual já foi visualizada.
--- Se for uma versão nova (ou primeira instalação), abre a janela UMA ÚNICA VEZ e grava a versão no banco.
---@param dbTable table|nil
function ChangelogView:checkVersionOnLogin(dbTable)
    local db = dbTable or _G.GM_DB
    if type(db) ~= "table" then return end

    local currentVer = getAddonVersion()
    local lastSeen = db.lastChangelogVersion or db.lastSeenVersion

    if lastSeen ~= currentVer then
        -- Versão nova detectada! Abre a janela do Changelog
        self:show(currentVer)
        -- Marca a versão atual como visualizada para não abrir novamente nesta versão
        db.lastChangelogVersion = currentVer
        db.lastSeenVersion = currentVer
    end
end

_G.ChangelogView = ChangelogView
