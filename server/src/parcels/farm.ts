/**
 * 玩家地块内的农场状态（C-31）与它的命令：首次进入发一次赠品（Q-39、Q-40），
 * 放房子要扣蓝图且不压开垦格和作物，开垦要有锄头且不在房子占地内，只能在开垦格上播种并扣种子，
 * 按服务端时间判成熟，收获入包。
 * C-37：服务端有地块几何（geometry.ts，从托管数据集核对过的）时，放建筑、挪建筑只能整栋在核心区、不压保护通道和没清的
 * 院子原有杂物（Q-40），开垦只在核心区的合法空格（Q-39），外围采集要物件在外围、玩家报的位置在地块上且够近（见 groundRefusal
 * 和 gather）。没有几何时（没接数据集的测试和 QA 服务）这些仍只由客户端（C-33、C-34、C-60）判断。
 * C-354：院子原有杂物由服务端按几何自己摆（yard.ts，FarmContext.yard），不再采信客户端报的格局；清院子杂物（clear_obstacle）
 * 也要取几何，格子要是一件杂物的编号格、报的种类要对得上。停在已下线数据集（r4）上的地块没有几何，这几类命令一律
 * DATASET_RETIRED（Q-583），其它命令照旧。
 *
 * 地块经济（C-58，0.4.3）：金币余额（开局 0，与主农场 P0 的金币分开）、按配置单价出售背包里的东西、
 * 按外围物件编号采集并按服务端时间刷新、卖过东西后领一次鸡舍蓝图。数值都在 dynamic_farm.json 的 economy。
 * 这些字段是在 v1 上追加的可选字段：C-31 时期的旧存档没有它们，读写时按默认值补上（见 withEconomy），
 * 不改版本号，0.4.2 客户端照常读。
 *
 * 买入（C-149，0.4.5）：在 Jasmine 柜台按 economy.buy_prices 的单价花金币买（先只有胡萝卜种子 9）。
 * 单价只看服务端配置，请求里带的价格被丢掉；金币不够整批拒绝，存档不变。不改存档字段。
 * 多栋建筑（C-150，0.4.5）：buildings 存每栋建筑的类型、位置、朝向（0–3 个 90°）和放下时的占地，类型、占地、蓝图、
 * 每类上限按 dynamic_farm.json 的 buildings 配置。服务端拒绝与其它建筑重叠、压开垦格或作物的放置，转向后的占地同样检查。
 * 旧存档只有 house（唯一一栋小屋）：读写时转成 buildings 里的一栋 cottage，位置、朝向、占地原样（见 withBuildings）；
 * house 字段保留为 buildings 里那栋 cottage 的镜像，0.4.4 及更早的客户端照常读出小屋。版本号不变。
 *
 * 体力（C-148，照搬 P0，见 energy.ts）：清障碍、开垦、播种、外围采集花体力，收获、出售、领蓝图、放建筑免费；
 * 不够时整批拒绝（NO_ENERGY），存档不变。农舍门口的休息（rest）SEN-C-628 起去掉，旧客户端发来按认不出的命令拒绝（SCHEMA）；
 * 改成在 Jasmine 那里领 Coffee（claim_coffee）、在背包里喝（drink_coffee），见 coffee.ts。
 * 体力存在 energy 字段，同样是在 v1 上追加的可选字段：没有它的存档按满体力算。
 *
 * 养殖和掉落物（C-154，0.4.5 鸡场）：规则里带 livestock 的建筑类型（鸡场 coop）放下时记下它的动物。在里面喂一次（feed）扣 1 个
 * 饲料（胡萝卜）和 energy.costs.feed 的体力，喂过 produce_seconds 后这只动物把产物（蛋）下在地上：drops 里一条掉落物，
 * 喂的那一刻就写好它在哪个落点、哪只动物下的、什么时候下（ready_at），到点前不能捡、客户端不画。人走近时客户端发 pick_up，
 * 服务端只核实这条掉落物在、已经下了，捡一次就从 drops 删掉，同一个编号不会再出现（编号取 drop_seq 递增，不复用）。
 * 不喂不产；每只动物同时只等一个；这栋建筑地上的（含没下的）到 max_ground 就不能再喂。drops、drop_seq 也是 v1 上追加的可选字段。
 *
 * 浇水（C-151，所有者 SEN-C-137#6、#15）：播下的作物是干土、不计时（watered_at 为 null，ripe_at 为 NEVER）；
 * 在井（watering.well 类建筑）旁打水（draw_water，花体力），水桶装满 pail_uses 次，每浇一格（water）用一次，浇过才从那一刻起长。
 * 服务端不知道人站在哪，“人在井边”由客户端限定；这里核实井已盖好、有水桶、桶里的次数、格子播下了还没浇。
 * 桶里的次数存在 pail_water，补发记录存在 grants，都是在 v1 上追加的字段：旧存档没有时按 0 次、没补发过算。
 * C-151 以前种下的作物没有 watered_at，按已浇过算，照原来的 ripe_at 成熟。
 *
 * 铲平（C-292，所有者 SEN-C-277#9）：有锄头时把一格耕地（含种着作物的）铲回空地（flatten），之后可以再开垦。不花体力，
 * 也不退开垦花的体力；作物一起没了、不退种子，且命令要带 crop: true（客户端弹过确认），否则 HAS_CROP。不改存档字段。
 *
 * 农场等级（C-152，照 P0 家园等级）：在 Scott 处升级（upgrade_farm），花 farm_levels 里下一级的金币和材料，不花体力；
 * 材料或金币不够整批拒绝，存档不变。每级体力上限 +energy.per_level；某一级写了 buildings 的，从这一级起那类建筑能多盖
 * （井：3 级 2 口、5 级 3 口），送的 gift（井的蓝图）升级时进背包。不限制开垦格数（所有者 SEN-C-137#10）。
 * 等级存在 level，也是在 v1 上追加的字段：旧存档没有时按 1 级。换数据集不动等级。
 *
 * 牛棚（C-181，0.4.6）：照鸡场，是又一类养殖建筑（barn），盖的时候除蓝图外扣 materials（木材、石头）；喂一次扣 livestock.feed_amount
 * 个饲料（2 根胡萝卜），一次仍只产一份（牛奶）。牛棚蓝图在 Scott 处花金币买：economy.blueprints 里带 coins 的蓝图，claim_blueprint
 * 时扣这么多金币，不够整批拒绝（NOT_ENOUGH_COINS），只能买一次（同 blueprints_claimed）。不加存档字段，版本号不变。
 * C-192（SEN-Q-282）：蓝图 600 金币，还要农场到 min_level 级（2 级），不到报 CONDITION_NOT_MET {level, min_level}；地上最多 2 份奶。
 *
 * 羊圈（C-182，0.4.6，SEN-Q-282）：照牛棚，又一类养殖建筑（sheep_pen），6×6，盖的时候扣 15 木材 + 15 石头；4 只羊，喂一次扣 3 份
 * 野草药、1 体力，30 分钟后产 1 份羊毛，地上最多 4 份。蓝图 1,200 金币，要累计交过 min_requests 张委托单（15，requests_done）
 * 且农场到 3 级：先看委托单数，不到报 CONDITION_NOT_MET {requests_done, min_requests}，再看等级、金币。不加存档字段，版本号不变。
 *
 * 驿站委托板（C-191，照搬 P0 系统委托板，见 requests.ts）：board 存两格单子和今天交了几单、发了多少完成奖，requests_done
 * 是累计交了几单（羊圈解锁要用）。接单、交单、放弃（accept_request / deliver_request / drop_request）不花体力，“人在驿站”由客户端限定。
 * 每批命令前后各补一次委托板（settleBoard），读档在副本上补。board、requests_done 也是 v1 上追加的字段：旧存档按空板、0 单读。
 * 换数据集不动委托板。
 *
 * 种子兜底（C-197，见 seed_aid.ts）：没钱、没种子、没作物时，在 Jasmine 那里 claim_seed_aid，每个玩家日送一次种子；
 * seed_aid_day 记最近一次送的玩家日，也是 v1 上追加的字段：旧存档没有时按没送过读。换数据集不动它。
 *
 * Coffee（SEN-C-628，见 coffee.ts）：claim_coffee 在 Jasmine 那里免费领 1 杯（冷却、背包上限按规则 coffee），drink_coffee 喝 1 杯回体力。
 * coffee_at 记上次领取的服务端时间，是在 v1 上追加的可选字段：没领过的存档没有。换数据集不动它。
 *
 * 新作物（C-231，0.4.7，数值照 SEN-C-223 报告，所有者 SEN-Q-342）：小麦、土豆、卷心菜、玉米、南瓜照胡萝卜种、浇、收、卖。买种子时
 * 农场不到作物的 min_level（卷心菜、玉米 2 级，南瓜 4 级）报 CONDITION_NOT_MET {level, min_level}，金币和背包都不动。牛棚改喂 5 根玉米，
 * 不再收胡萝卜（规则 livestock.feed 换了，代码不分作物）；喂过还没下的奶照原来的 ready_at 下。已有牛棚的老存档在 0.4.7 第一次进农场时
 * 送 10 根玉米（rules.building_grants，见 grant），新玩家第一次进入就记下、以后盖了牛棚也不送。不加存档字段，版本号不变。
 * 高级作物（C-309，0.4.8，SEN-C-306 §4，所有者 SEN-Q-468）：菠萝、甘薯 5 级，草莓 6 级，甜瓜 7 级，同一条 min_level 规则；
 * 农场 6、7 级只是 farm_levels 多两项，代码不变。
 * 钓鱼（C-232，0.4.7，见 fishing.ts）：Aquatic Park 码头投竿、收线小游戏由服务端重放判定、鱼进背包；第一次到码头送新手竿，
 * 鱼竿和鱼饵在 Jasmine 柜台买（buy，限量见 fishing.goods）。存在 fishing，也是 v1 上追加的可选字段：旧存档按没钓过读。换数据集不动它。
 *
 * 旧牛棚（C-209）：C-202 之前盖的 8×6 牛棚（存档里没有 cutouts）读档时拆掉，蓝图、材料和它的奶退进背包，玩家按新占地重新摆
 * （见 retireDraftBuildings）。不加字段，版本号不变。
 *
 * 移动和收回（C-229，0.4.7，设计稿 SEN-C-227 D-555 README §5，所有者 SEN-Q-344 D1–D3）：move_building 把一栋建筑挪到新位置、
 * 新朝向，占地校验和 place_building 相同，只是不算它自己原来的格；它的动物、地上的掉落物（按建筑里的落点记，随建筑走）、
 * 正在产的计时都不变，不花蓝图、材料和体力。store_building 把一栋建筑收回成蓝图：蓝图一张和规则 materials 全数退进背包（D1），
 * 地上已经下了的产物进背包，动物跟着拆掉（再摆放时照规则带上，和 C-209 一样；SEN-C-600 起买过的动物记下、再摆时带回）；小屋不能收回（D3，CANNOT_STORE），
 * 喂过还没下的不能收回（D2，PRODUCING，带最晚那份的 ready_at），不退饲料、不丢产出。两条命令都不花体力，只能由地块主人发
 * （路由按 token 查本人地块）。不加存档字段，版本号不变。SEN-C-800 起 store_building 下线，拆掉走 save_layout（见下）。
 *
 * 小屋室内厨房（C-224，0.4.7，见 kitchen.ts）：cook / cook_inputs / collect_dish 在小屋的灶上做菜，玩烹饪小游戏，服务端凭种子和输入重放判品质；
 * eat 吃背包里的菜回体力（每天有上限，可以吃到体力上限 + 50）；菜在 Jasmine 那里按菜谱的三档售价卖。都不花体力。
 * 存档 kitchen（锅、厨房升级、开锅序号、当天吃菜的记录）是在 v1 上追加的可选字段：旧存档没有时按空厨房读，版本号不变。
 * 厨房升级（SEN-C-225，0.4.7，见 kitchen.ts）：buy_kitchen_upgrade 在 Scott 处买调料架、保温柜、厨房扩建（等级、木材石头、金币），
 * 买到就装好；有保温柜后出锅的菜先进柜（kitchen.cabinet），eat from: 'cabinet' 吃柜里的、cabinet_take 拿进背包。都不花体力。
 *
 * 资源自动刷新（C-307，0.4.8，见 regrow.ts）：每批命令开头先结算到 now（settleFarm）：按院子格局（yard，C-354 起有几何时服务端摆）
 * 每 8 小时刷杂草、草丛、树苗、石头、树枝（wild），树苗长成小树、大树，大树撒种，草丛蔓延；空着的耕地 72 小时退回普通地
 * （idle 记每格从什么时候空着：开垦、收获时记下，播种时去掉）。clear_wild 清掉一格刷出来的东西，体力和掉落按它的清理类别
 * （C-290 的 economy.clear_drops），不占 cleared_drops 的次数。建筑、开垦不能压刷出来的东西（CELL_OCCUPIED）。
 * yard、wild、regrow、idle 都是在 v1 上追加的可选字段：旧存档没有时按没刷过读；换数据集时 yard、wild、idle 清空。
 *
 * 买动物（SEN-C-600，所有者 SEN-C-592#3）：新建的鸡棚、牛棚、羊圈各只带 1 只（规则 livestock.animals）；buy_animal 在 Scott 处给已建的
 * 这栋加 1 只，扣规则 livestock.buy 里这一只的金币和饲料（鸡胡萝卜、牛玉米、羊野草药），到上限、饲料或金币不够整批拒绝。
 * （SEN-C-816 起买到的进背包，SEN-C-825 起一次买一批，见下面“动物进出背包”。）
 * 新动物接在 animals 末尾，喂养、产出、掉落照旧按只。不花体力。买过的动物不因收回、换数据集丢掉：拆掉时不止 1 只的记进
 * stored_animals（v1 上追加的可选字段），再摆这一类时带回来；版本号不变。
 * 老存档里多出的动物由部署时的一次性迁移删掉（livestock_trim.ts），不在读档、命令里做。
 *
 * 装扮部件（SEN-C-507，规则 SEN-C-497#4，见 wardrobe.ts）：buy 的 item 是 wardrobe.prices 里的部件时按部件买（一次一件，
 * 记进 parts_bought，不进背包）；save_outfit 存穿搭（outfit），每件都要已拥有（内置的默认拥有）。都不花体力。
 * parts_bought、outfit 是在 v1 上追加的可选字段：没买过、没存过的存档没有；换数据集不动。
 *
 * 老存档清档（C-751，R49，见 ops/farm_wipe.ts）：认领行留着，存档换成新档，只带回衣柜（parts_bought、outfit），另记换代号 generation
 * （v1 上追加的可选字段，从没清过的存档没有）。版本号不变。
 * 蓝图、价钱和开垦区（SEN-C-776，最终版第 9、10 节 R23–R31，见 blueprints.ts、land.ts）：蓝图是“领过一直能建”的清单，开局就有小屋、
 * 井、鸡舍（economy.blueprints.<类>.start），其余到级在 Scott 处免费领（claim_blueprint 只记 blueprints_claimed，不进背包），放建筑
 * 不再扣蓝图；除小屋外不限座数（井不再随等级），同一块地上同种建筑每多一座金币和材料 ×1.25（井、小屋不涨）。旧存档背包里剩的
 * 蓝图读档时记成领过、从背包去掉（retireDraftBuildings 里的 bagBlueprintsToClaimed）。收回（store_building，C-229）按所有者 SEN-Q-1245 改成拆掉：退再盖回来的价的 1/5，
 * 命令名不变。能用的地 = 开垦区（开垦格 + 建筑占地），开局 120 格，2–8 级在 Scott 处买扩地（expand_land），买了几块记在 land_steps。
 * 动态农场第 2 批（SEN-C-775，C-748 最终版第 6、7、12 节，所有者 SEN-Q-1201 选 A；做法见 docs/plans/C-775.md）：
 * - 作物（R12–R14）：新加 12 种作物；种子按种植等级卖（skills.farming，SKILL_LOW），背包里已有的种子照常能播。施肥（fertilize）：
 *   种植 6 级起，在种下还没收的一格上花 5 金币施一次，收的时候多 25%（零头在施肥时由服务端掷，记 fertilizer_roll，见 fertilizerBonus）；作物记 fertilized。
 * - 果树（R14）：buildings 里带 fruit 的 2×2 建筑，树苗就是它的蓝图；树苗在 Jasmine 那里一次买一棵（价钱见 rules.ts SaplingRule），
 *   农场 6、10、13 级各送一棵。种下记 fruit_day（玩家日序号）；每 every_days 个玩家日熟一次，最多挂 max_hang 次；pick_fruit 收一棵，
 *   花 1 体力，果子进背包；没挂满时没熟满一轮的进度留着，挂满了从今天重新数（fruitDayAfterPick）。换数据集时树苗退回背包。果树不走蓝图：种下要背包里的树苗（扣掉），不按 ×1.25 收钱，
 *   拆掉不退（价钱是 0）；占开垦区的地。
 *   种树苗（升级送的也一样）要种植到 sapling.farming（SKILL_LOW）。
 * - 养殖（R15–R17）：动物按 livestock.open 的农场等级和养殖等级开放；开放前盖下的棚是空的（牛棚、羊圈规则里本来就不带动物），
 *   在 Scott 处买第一只（buy.first，CONDITION_NOT_MET / SKILL_LOW），之后照 buy.batches 一批一批买（SEN-C-825），带 ranching 的要养殖到级。
 *   饲料槽（R16）：feed 带 count，一次往饲料槽加几份（每份 feed_amount 个饲料、1 体力），每份排进最早空下来的那只的队：
 *   开始吃的时刻 = max(现在, 它上一份下的时刻)，下的时刻 = 开始 + 这一份的周期（首次进入后 newbie.hours 小时内按新手期）。
 *   掉落物在喂的那一刻就写好（和以前一样），所以不用结算，你不在也照下。这栋地上的产物（喂了没下的加下了没捡的）不超过
 *   只数 × 每只份数（TROUGH_FULL，rules.ts troughCap）。落点不够时叠在已有落点上。
 * 动物进出背包（SEN-C-816，设计 SEN-C-784 v5，所有者 SEN-Q-1283 选 A、SEN-Q-1254 选 A）：背包里的动物记在 bag_animals（跟人走，
 * 按棚的类型，每只记样子，先进先出；没有动物的存档没有这一项，版本号不变）。
 * - buy_animal 买到的进背包，不再住进棚：这一种一共几只（所有地块上同种棚里的 + 背包里的；别的地块上的由存储层记在 other_animals）
 *   到 buy.max（名额，rules.ts animalQuota）就拒（ANIMAL_LIMIT），
 *   价钱按一共几只取（没有就是第一只 buy.first，开放等级照旧只管第一只），棚满了也能买；命令里的 building 只用来认这一种，要是这块地上的这种棚。
 * - SEN-C-825（设计 SEN-C-784 v5 §3，SEN-C-771 细则 4，批价照 SEN-C-748 R15）：一条 buy_animal 买下一整批（rules.ts nextAnimals：
 *   第 2–3 只鸡一批 2 只 140 金……），整批进背包；名额剩不下这一批（ANIMAL_LIMIT）或养殖等级不到这一批（SKILL_LOW）整批拒绝。
 * - place_animal：把背包里这一种最早进来的一只放进这座棚，棚满了（这座的等级住得下的，SEN-C-795 houseCapacity）拒 HOUSE_FULL；
 *   背包里没有这一种拒 NO_ANIMAL。
 * - stow_animal：这座棚里最后住进来的一只收回背包；它已经下了的产物进背包、照常给经验，正在产的那一份没了，饲料槽里排在它后面的
 *   几份留给棚里其它动物（一只都不剩时退回饲料）。
 * - 拆棚（save_layout 的 demolish，哪怕只有 1 只）、换数据集、C-209 拆旧棚、放弃买来的地（SEN-C-779 abandonPlotFarm）时，
 *   棚里的动物全部进背包（取代 SEN-C-600 的 stored_animals）；
 *   旧存档里的 stored_animals 读档时并进 bag_animals。
 * - 背包里的动物不吃、不产、不饿、不占背包格（不在 bag 里），算名额。养殖棚盖下都是空的；农场升到这一种开放的那一级时送的开局动物
 *   （livestock.animals，鸡 2 级送 1 只）进背包（giftAnimals，SEN-C-771 细则 5）。
 * 编辑模式（SEN-C-800，设计稿 SEN-C-783 第 3 版第 4、5 节，所有者 SEN-Q-1264 选 A、SEN-Q-1254 选 A）：收起下线，store_building 去掉；
 * 挪、转、拆在客户端本机记着，Save 时一条 save_layout 发来这块地全部改动：改过的建筑最终的 x、y、rotation（moves），要拆的（demolish）。
 * 按最终布局整体判（不按先后，两座互换位置也能存）：每座挪过的建筑在最终布局里照 place_building 的占地校验（别的建筑按它们最终的位置，
 * 拆掉的不占地），全部合法才一起落盘，否则一处不改，拒绝的细节带 building。拆掉退再盖回来的价的 1/5（同一类拆几座按座数依次少一算），
 * 已下的产物进背包，正在产的那份没了、照样能拆（SEN-Q-1254 A，以前的 PRODUCING 不再有）；小屋不能拆（CANNOT_DEMOLISH）；
 * 棚里有动物的也能拆，动物全部进背包（SEN-C-816 放开 C-800 的 HAS_ANIMALS）。不花体力，不加存档字段。
 * 拆果树（SEN-C-775 的果树价钱是 0）按所有者 SEN-Q-1296 选 A 退当时树苗价的 economy.demolish.sapling（金币），熟了挂着的果子进背包（demolishBack）。
 * 多块地（SEN-C-752，见 plots.ts）：这里的 ParcelFarmState 是一块地的扁平农场（人身上的东西加这块地上的东西），命令都在它上面做，
 * 客户端拿到的也是它，和以前逐字段相同。库里按块存：地上的东西（plots.ts PLOT_FIELDS）在 plots 里每块一项，每座建筑记所在地块，
 * 其余跟人走；存储层读出时拼、写回时拆。旧格式的存档就是第一块地的扁平农场，下次写入时存成按块存。
 * 动态农场第 4 批（SEN-C-777，C-748 最终版第 8、11 节 R18–R22、R37；做法见 docs/plans/C-777.md 和 processing.ts）：7 种加工建筑和工作台
 * （processing.buildings）各有一个队，记在建筑的 jobs 上（随地块走）；process 排配方、collect_goods 收货（给烹饪、制造经验）、craft 在工作台
 * 当场做工具、鱼笼、鱼饵，buy_farm_upgrade 在 Scott 处买加工排队上限（10 → 16 小时）和自动喂料器（饲料槽 10 → 16 小时），记在 farm_upgrades
 * （跟人走）。都不花体力。拆掉加工建筑（save_layout）时做好的进背包、正在做的那件没了、还没开始的退原料；换数据集时做好的进背包、没做好的退原料。农场升级要交的菜（dish_<菜>）
 * 哪种品质都算（levelItemIds）。jobs、farm_upgrades 是 v1 上追加的可选字段，版本号不变。
 * 第二、三块地（SEN-C-779，见 new_plots.ts）：买来的地带 bought（第几块、格数、付的钱、特色产线）。它的开垦区买下就是 bought.cells，
 * 不能扩地（LAND_MAX）、不能盖小屋（家只在第一块地）、不刷杂草、耕地不退回（R34）；collect_line 收这块地的特色产线，不花体力。
 * 委托板“要有某种建筑”看所有地块：存储层读出时把别的地块上有的建筑类型放进 other_buildings（只读，不存）。
 * 锁定数量（SEN-C-818，设计 SEN-C-799 v4，所有者 SEN-Q-1290 选 A、SEN-Q-1284）：玩家在背包或 Jasmine 柜台长按一样能卖的东西
 * （economy.sell_prices 里有的），自己设“要留几个”，存在 locks（物品 → 锁定数，跟人走，0 就去掉；没锁过的存档没有这一项，版本号不变）。
 * set_lock 设一样东西的锁定数：0 到 economy.lock_max（rules.ts lockMax，不看拥有数，可以比拥有的多），不是能卖的东西拒 NOT_LOCKABLE，
 * 超过上限拒 LOCK_RANGE；不花体力。锁定只挡卖出：sell 的个数大于“拥有 − 锁定”拒 LOCKED（客户端灰键已经挡住，这里兜底）。
 * 别的消耗（交东西、委托单、加工、做菜、喂动物、播种、吃喝）不看锁定，用掉以后锁定数也不变，只有玩家自己改或解锁才变。
 * 动态农场第 7 批（SEN-C-780，C-748 最终版第 12 节 R41；见 rare.ts、docs/plans/C-780.md）：收作物、果子、捡动物产物、采集、清杂物在内容
 * 8 级起掉稀有材料（150 次保底，记在 rare，跟人走，v1 上追加的可选字段）；拿稀有材料当种子的 sow 要种植到这种作物的等级（SKILL_LOW，金南瓜 11 级）。
 */
import { dayIndex, dayKey, energyCost, nextTickIn, settleEnergy, spendEnergy, type EnergyState } from './energy.js';
import { boardOf, emptyBoard, hash32, requestCommand, settleBoard, type BoardState } from './requests.js';
import { claimSeedAid } from './seed_aid.js';
import { claimCoffee, drinkCoffee, isCoffeeAt } from './coffee.js';
import { emptyKitchen, kitchenCommand, kitchenOf, parseDish, parseKitchenCommand, sellPrice, type KitchenCommand, type KitchenState } from './kitchen.js';
import { fishingCommand, fishingOf, goodsRefusal, parseFishingCommand, type FishingCommand, type FishingState } from './fishing.js';
import { parsePizzaCommand, pizzaCommand, pizzaOf, settlePizza, type PizzaCommand, type PizzaState } from './pizza.js';
import { animalQuota, buildingMax, lockMax, clearDropOf, FISH_ANY, gatherSourceOf, hasPump, HOME_BUILDING, MAX_BUILDINGS, nextAnimals, nextFarmLevel, MARKET_SHOP, ownCells, pailUses, saplingTree, seedLevel,
  seedSkill, shopDaily, shopOf, troughCap, houseBonus, houseCapacity, houseLevelOf, nextHouseLevel, upgradesCost, type Cutout, type LivestockRule,
  type ParcelRules } from './rules.js';
import { onClear, onFruit, onGather, onHarvest, onPickUp, openRefusal, skillLevel, skillsOf, skillShort, type SkillState } from './skills.js';
import { isRare, rareOf, type RareRoll, type RareState } from './rare.js';
import { keyedRoll, rollKeyOf } from './rolls.js';
import { markIdle, obstacleCells, parseYard, regrowFieldsOf, settleRegrow, wildClearOf, type RegrowState, type WildState, type YardMap } from './regrow.js';
import { cellFlags, CORE, GAME_CELL_M, flagsAt, outerPool, PATH, type ParcelGeometry } from './geometry.js';
import { outfitRefusal, parseOutfit, partPrice, partsBoughtOf, type WardrobeCatalog } from './wardrobe.js';
import type { Appearance } from '../p0/online/appearance.js';
import { blueprintLevel, blueprintOwned, buildingPrice, buildingsCost, demolishRefund, upgradeRefund, type BuildingPrice } from './blueprints.js';
import { coreCountOf, inLandZone, landArea, landCap, landStepsOf, landTargets, landZone, nextLandOffer, type LandRect, type LandRules } from './land.js';
import { demolishJobs, farmUpgradesOf, jobsOf, parseProcessingCommand, processingCommand, refundJobs, trapsOf, troughHours, type JobState,
  type ProcessingCommand, type TrapState } from './processing.js';
import { boughtOf, collectLine, lineReady, plotRefund, type BoughtPlot } from './new_plots.js';

/** SEN-C-778：这个玩家日（YYYY-MM-DD，同体力的 day）在无人小摊买过的限量东西各几个。 */
export interface ShopBought { day: string; counts: Record<string, number> }

/** 存档里的 shop_bought 读成 ShopBought；不成形的为 null，个数里不成形的条目丢掉。 */
export function shopBoughtOf(v: unknown): ShopBought | null {
  if (!v || typeof v !== 'object' || Array.isArray(v)) return null;
  const { day, counts } = v as { day?: unknown; counts?: unknown };
  if (typeof day !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(day)) return null;
  const out: Record<string, number> = {};
  if (counts && typeof counts === 'object' && !Array.isArray(counts))
    for (const [id, n] of Object.entries(counts)) if (Number.isInteger(n) && (n as number) > 0) out[id] = n as number;
  return { day, counts: out };
}

export const FARM_STATE_VERSION = 1;
/** 格坐标上限与每类格数上限；地块总格数不超过 8192（客户端 parcel_metadata）。 */
export const MAX_COORD = 1024;
export const MAX_CELLS = 8192;
export const MAX_BATCH = 50;
/** 金币上限；出售会让余额超过它就拒绝。 */
export const MAX_COINS = 1_000_000_000;
/** 一条出售命令最多卖的个数。 */
export const MAX_SELL_COUNT = 999;
/** SEN-C-818：命令和存档里锁定数的形状上限（规则 economy.lock_max 最多这么大，实际上限看规则）。 */
export const MAX_LOCK_COUNT = 99_999;
/** 命令里建筑、掉落物编号的上限。 */
export const MAX_ID = 2 ** 31 - 1;
/** SEN-C-857：存档按钥匙放过几次鱼笼（trap_sets）；没有或不成形按 0。 */
export const trapSetsOf = (s: { trap_sets?: unknown }): number =>
  Number.isInteger(s.trap_sets) && (s.trap_sets as number) >= 0 && (s.trap_sets as number) <= MAX_ID ? s.trap_sets as number : 0;
/** 一条买入命令最多买的个数（C-149）。 */
export const MAX_BUY_COUNT = 999;
/** SEN-C-775：一条 feed 最多往饲料槽加几份（一栋最多 MAX_GROUND_DROPS 份）。 */
export const MAX_FEED_COUNT = 512;
/** SEN-C-509：测试服调试加金币一次最多加的数（测试包的按钮一次加 1000）。 */
export const MAX_DEBUG_COINS = 10_000;
/** 采集记录最多条数（外围物件总数远低于此）；过了刷新时间的记录在下次采集时清掉。 */
export const MAX_GATHERED = 4096;

export interface HouseState { model: string; x: number; y: number; width: number; depth: number; rotation: number; built_at: number }
/**
 * 一栋建筑（C-150）。x,y 是占地 x、y 最小的格；width/depth 是放下时配置里的未转向占地，之后改配置不影响已建的；
 * rotation 是转了几个 90°（0–3），转 1、3 时宽深互换。id 在本块地现有建筑里唯一（放下时取现有最大 id + 1），
 * 以后按栋操作（喂鸡、移动）用它。
 */
export interface BuildingState extends HouseState {
  id: number; type: string;
  /** C-154：养殖建筑放下时的动物（规则 livestock.animals 的副本，以后改配置不影响已建的）；普通建筑没有。 */
  animals?: string[];
  /** C-202：放下时规则里的缺口（cutouts 的副本，以后改配置不影响已建的）；这些格不算它的占地。规则没写缺口的建筑没有。 */
  cutouts?: Cutout[];
  /** SEN-C-775：果树从哪个玩家日（energy.ts dayIndex）起数熟了几次（种下、收过的那天）；不是果树没有。 */
  fruit_day?: number;
  /** SEN-C-777：加工建筑的队（processing.ts），按排的先后；空队、不是加工建筑没有。 */
  jobs?: JobState[];
  /**
   * SEN-C-795（R17 每栋单独升，SEN-Q-1254 A）：养殖建筑这一座的等级，升过级才有（2 起）；没有按 1 级（新盖的、老存档）。
   * 读的时候过 rules.ts houseLevelOf（不成形按 1，超过规则最高一级按最高）。
   */
  level?: number;
}
/**
 * 地上的一个掉落物（C-154）：id 在本块地永不复用；item × amount 是捡到什么；building / animal / spot 是哪栋建筑里哪只动物
 * 下在第几个落点（建筑规则 livestock.spots）；ready_at 之后才在地上、才能捡。
 */
export interface DropState { id: number; item: string; amount: number; building: number; animal: number; spot: number; ready_at: number }
/**
 * 地里的一棵作物。watered_at（C-151）：浇水的服务端时间，从这一刻起长；null 是播下还没浇（干土），这时 ripe_at 为 NEVER；
 * 没有这个字段的是 C-151 以前种下的，按已浇过算。
 */
export interface CropState {
  crop: string; planted_at: number; ripe_at: number; watered_at?: number | null;
  /** SEN-C-775：施过肥（收的时候多 fertilizer.bonus_percent%）；没施过没有这一项。 */
  fertilized?: true;
  /** C-775#48：施肥时掷的 0–99，小于零头（yield × bonus_percent % 100）就多收一个；早先的存档没有。 */
  fertilizer_roll?: number;
}
/**
 * 还没浇水的作物的 ripe_at（C-151）：JS 时间能表示的最晚时刻，永远不熟。存一个数而不是 null，
 * 0.4.4 及更早的客户端照常读出存档，只是把它当成一直在长；收获照样被服务端拒绝。
 */
export const NEVER = 8_640_000_000_000_000;
/** 播下了还没浇水（C-151）。 */
export const isDry = (crop: CropState): boolean => crop.watered_at === null;
export interface ParcelFarmState {
  v: typeof FARM_STATE_VERSION;
  /** C-150：地上的建筑，按放下先后排列。 */
  buildings: BuildingState[];
  /** buildings 里那栋 cottage 的镜像（没有为 null），给 0.4.4 及更早的客户端读；以 buildings 为准，不单独写。 */
  house: HouseState | null;
  /** 已清理障碍的格，"x,y"。 */
  cleared: string[];
  /** 已开垦格，"x,y"；收获后仍是开垦格。 */
  tilled: string[];
  crops: Record<string, CropState>;
  bag: Record<string, number>;
  /** 首次进入自家地块的赠品发放时间；null 表示还没进过。发过就不再发。 */
  welcomed_at: number | null;
  /** C-58：地块金币余额，开局 0；只由出售增加。 */
  coins: number;
  /** C-58：成功出售的次数（领蓝图的条件）。 */
  sales: number;
  /** C-58：外围物件编号 → 最近一次采集的服务端时间；刷新后的记录会被清掉。 */
  gathered: Record<string, number>;
  /** C-58：已领取的一次性蓝图编号 → 领取时间。 */
  blueprints_claimed: Record<string, number>;
  /** C-148：体力与上次结算时间、最近一次休息的玩家日；没有时按满体力（energy.ts energyOf）。 */
  energy?: EnergyState;
  /** C-154：地上的掉落物（含已喂、还没下的），按产生先后。 */
  drops: DropState[];
  /** C-154：上一个掉落物的编号；新掉落物取它 + 1。 */
  drop_seq: number;
  /** C-151：水桶里还能浇几格（0 到 watering.pail_uses）。 */
  pail_water: number;
  /** C-151：已发过的一次性补发编号 → 发放时间（rules.grants）。 */
  grants: Record<string, number>;
  /** C-152：农场等级，从 1 起。 */
  level: number;
  /** C-191：驿站委托板的格子、单号和今天的单数、完成奖（requests.ts）。 */
  board: BoardState;
  /** C-191：累计交了几单委托（羊圈解锁要用）。 */
  requests_done: number;
  /** C-197：最近一次领种子兜底的玩家日（YYYY-MM-DD）；没领过为 null。 */
  seed_aid_day: string | null;
  /** SEN-C-628：上次在 Jasmine 那里领 Coffee 的服务端时间；没领过的存档没有这一项。 */
  coffee_at?: number;
  /** C-224：小屋厨房的锅、厨房升级、开锅序号和当天吃菜的记录（kitchen.ts）。 */
  kitchen: KitchenState;
  /** C-232：码头钓鱼（fishing.ts）；没钓过、没到过码头的存档没有这一项。 */
  fishing?: FishingState;
  /** SEN-C-437：北滩披萨店（pizza.ts）；没进过披萨店做事的存档没有这一项。 */
  pizza?: PizzaState;
  /** SEN-C-778：这个玩家日在无人小摊买过的限量东西（economy.shops 的 daily）；没买过的存档没有这一项。跟人走。 */
  shop_bought?: ShopBought;
  /** C-290：清院子杂物给过几次掉落，按类（economy.clear_drops 的键）；没清出过掉落的存档没有这一项。 */
  cleared_drops?: Record<string, number>;
  /** C-307：客户端报的院子格局（核心区、保护通道、原有杂物，regrow.ts）；没报过的存档没有。 */
  yard?: YardMap;
  /** C-307：刷出来的东西，格 → 类和这一段从哪个时段开始。 */
  wild?: Record<string, WildState>;
  /** C-307：刷新结算到哪个时段、从哪个时段起冒新东西。 */
  regrow?: RegrowState;
  /** C-307：空着的耕地从什么时候空着（服务端时间）。 */
  idle?: Record<string, number>;
  /** SEN-C-507：用金币买过的装扮部件 → 买的服务端时间；内置部件默认拥有，不记在这里。没买过的存档没有这一项。 */
  parts_bought?: Record<string, number>;
  /** SEN-C-507：服务端存的穿搭（联机同一种格式），保存时每件都已拥有；没存过的存档没有这一项。 */
  outfit?: Appearance;
  /**
   * SEN-C-600：收回（C-229 的 store_building，SEN-C-800 下线）或换数据集时拆掉的养殖建筑里不止 1 只的动物，按建筑类型、按拆的先后；再摆这一类时
   * 取第一份带上（买过的动物不丢）。没有这样拆过的存档没有这一项。SEN-C-816 起不再写：读档时并进 bag_animals（withEconomy）。
   */
  stored_animals?: Record<string, string[][]>;
  /**
   * SEN-C-816：背包里的动物，按棚的类型（coop / barn / sheep_pen），每只记样子，先进来的在前（放进棚取第一只）。跟人走，
   * 不吃不产、不占背包格、算名额。没有动物的存档没有这一项。
   */
  bag_animals?: Record<string, string[]>;
  /** SEN-C-754：9 个技能的累计经验、拿过的第一次奖励、当天出锅几道（skills.ts）；没攒过经验的存档没有这一项。 */
  skills?: SkillState;
  /**
   * C-751（R49）：换代号。老存档清档（ops/farm_wipe.ts）换成的新档带它，从 1 起，每清一次加一；从没清过的存档没有这一项（按 0 算）。
   * 客户端发现这块地的换代号和设备上记的不同，就清掉设备上这块地的引导标记（parcel_generation.gd）。命令、进入、换数据集都不动它。
   */
  generation?: number;
  /**
   * SEN-C-805：清档后老玩家那一次免费重选起步地用掉了还是放弃了（repick.ts 说明）；没用过、也没放弃过的存档没有这一项。
   * 跟人走（不在 PLOT_FIELDS）；清档换成的新档没有它，所以每清一次档有一次机会。
   */
  repick?: RepickState;
  /** SEN-C-776（R29）：这块地买了几块扩地（land.ts）；没买过的存档没有这一项。地上的东西（plots.ts PLOT_FIELDS）。 */
  land_steps?: number;
  /**
   * SEN-C-777（R22、R37）：在 Scott 处买过的加工排队上限、自动喂料器 → 买的服务端时间（processing.ts）；跟人走，所有地块都生效。
   * 没买过的存档没有这一项。
   */
  farm_upgrades?: Record<string, number>;
  /** SEN-C-777（R20）：码头上的鱼笼格（processing.ts），每格 {set_at, fish} 或 null；跟人走。没放过的存档没有这一项。 */
  traps?: (TrapState | null)[];
  /**
   * SEN-C-857：正式服按钥匙放过几次鱼笼（鱼笼的鱼的掷数标签 trap:<次数>:<第几条>，farm.ts、rolls.ts）；跟人走。只增不减；
   * 本地替身、共用用例和没放过的存档没有这一项（按 0 读）。
   */
  trap_sets?: number;
  /** SEN-C-780（R41）：每种稀有材料从上次掉起没掉的次数、一共掷过几次（rare.ts）；跟人走。没掷过的存档没有这一项。 */
  rare?: RareState;
  /**
   * SEN-C-848：服务端随机结果（稀有材料、施肥零头、披萨）的钥匙，32 字节十六进制（rolls.ts）；只在库里，不回给客户端（routes.ts
   * farmView）。跟人走。认领、进农场时定下；本地替身、共用用例和早先的存档没有这一项。
   */
  roll_key?: string;
  /**
   * SEN-C-776（R30）：这块地的开垦区上限，进农场时按服务端的地块几何算好记下（routes.ts enter），客户端和没有几何的命令都读它；
   * 没进过（或没有几何来源）的存档没有这一项，按 land.default_core 算。地上的东西（PLOT_FIELDS）。
   */
  land_cap?: number;
  /** SEN-C-779：买来的第二、三块地（new_plots.ts）；第一块地没有这一项。地上的东西（PLOT_FIELDS）。 */
  bought?: BoughtPlot;
  /**
   * SEN-C-779：玩家别的地块上有的建筑类型（委托板“要有某种建筑”看所有地块，requests.ts）。存储层读出时按存档里别的地块填上，
   * 写回时丢掉，不存；只有一块地的没有这一项。
   */
  other_buildings?: string[];
  /**
   * SEN-C-816：玩家别的地块上的棚里每种动物几只（名额按人算，ownedAnimals）。和 other_buildings 一样由存储层读出时填上、写回时丢掉；
   * 只有一块地或别的地上没有动物的没有这一项。
   */
  other_animals?: Record<string, number>;
  /**
   * SEN-C-818：玩家锁定的个数，物品 → 1 到 MAX_LOCK_COUNT（只在卖出时看，见文件头）。跟人走（不在 PLOT_FIELDS）；没锁过的存档没有这一项。
   * 物品用光了锁定数照样留着。
   */
  locks?: Record<string, number>;
}

/** SEN-C-805：重选起步地的结果：moved 搬到了新地块，kept 留在原地（放弃重选），at 是服务端时间。 */
export interface RepickState { kind: 'moved' | 'kept'; at: number }

/** SEN-C-805：存档里的重选记录；不成形为 null（按没用过读）。 */
export function repickOf(raw: unknown): RepickState | null {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return null;
  const r = raw as { kind?: unknown; at?: unknown };
  return (r.kind === 'moved' || r.kind === 'kept') && Number.isSafeInteger(r.at) && (r.at as number) >= 0 ? { kind: r.kind, at: r.at as number } : null;
}

/** SEN-C-800：save_layout 里一座建筑最终的位置（新占地 x、y 最小的格）和朝向（转几个 90°）。 */
export interface LayoutMove { building: number; x: number; y: number; rotation: number }

export type FarmCommand =
  /** 旧客户端（0.4.4 及更早）放首栋小屋，等于 place_building cottage，只是第二栋时仍报 HOUSE_PLACED。 */
  | { type: 'place_house'; x: number; y: number; rotation?: number }
  | { type: 'place_building'; building: string; x: number; y: number; rotation: number }
  /** C-290：role 是这格杂物的类（weed / bush / tree / stone），决定体力和掉落；旧客户端不报，按 costs.clear_obstacle、不掉东西。 */
  | { type: 'clear_obstacle'; cell: string; role?: string }
  /** C-307：清掉一格刷出来的东西；kind 是客户端看到的类（体力按它报价），和存档不符（长大了）就拒绝 WILD_CHANGED。 */
  | { type: 'clear_wild'; cell: string; kind: string }
  | { type: 'till'; cell: string }
  /**
   * C-292：拿锄头把一格耕地铲回空地（之后可以再开垦）。不花体力，也不退开垦花的体力。格子上有作物时作物一起没了、不退种子；
   * 这时 crop 必须为 true（客户端弹过确认），否则拒绝（HAS_CROP），免得客户端看到的状态过期时把作物误铲掉。
   */
  | { type: 'flatten'; cell: string; crop?: boolean }
  | { type: 'sow'; cell: string; crop: string }
  | { type: 'harvest'; cell: string }
  | { type: 'sell'; item: string; count: number }
  /** SEN-C-818：把物品 item 的锁定数设成 count（0 是解锁）。 */
  | { type: 'set_lock'; item: string; count: number }
  | { type: 'buy'; item: string; count: number; shop?: string }
  /** C-37：at 是采的时候玩家站的位置，网格本地格坐标 [x, y]（可带小数，格 (x, y) 的中心是 x + 0.5, y + 0.5）；旧客户端不带。 */
  | { type: 'gather'; object: string; at?: [number, number] }
  | { type: 'claim_blueprint'; blueprint: string }
  /** C-154：在养殖建筑 building（建筑 id）里喂一次。SEN-C-775：count 是往饲料槽里加几份（不写为 1）。 */
  | { type: 'feed'; building: number; count?: number }
  /** SEN-C-775：给一格种下还没收的作物施肥。 */
  | { type: 'fertilize'; cell: string }
  /** SEN-C-775：收编号为 building 的果树上熟了的果子。 */
  | { type: 'pick_fruit'; building: number }
  /** SEN-C-600：在 Scott 处给编号为 building 的养殖建筑买 1 只动物。 */
  | { type: 'buy_animal'; building: number }
  /** SEN-C-816：把背包里这一种（编号为 building 的棚的类型）最早进来的一只放进这座棚。 */
  | { type: 'place_animal'; building: number }
  /** SEN-C-816：编号为 building 的棚里最后住进来的一只收回背包。 */
  | { type: 'stow_animal'; building: number }
  /** SEN-C-795：把编号为 building 的养殖建筑升一级（只升这一座、只付这一座的钱）。 */
  | { type: 'upgrade_building'; building: number }
  /** C-154：捡起地上的掉落物 drop（掉落物 id）。 */
  | { type: 'pick_up'; drop: number }
  /** C-151：在编号为 building 的井旁把水桶打满。 */
  | { type: 'draw_water'; building: number }
  /** C-151：浇一格播下还没浇的作物。 */
  | { type: 'water'; cell: string }
  /** C-152：在 Scott 处把农场升到下一级。 */
  | { type: 'upgrade_farm' }
  /** C-191：在驿站委托板上接单、交单、放弃，request 是单号。 */
  | { type: 'accept_request' | 'deliver_request' | 'drop_request'; request: number }
  /** C-197：在 Jasmine 那里领今天的种子兜底。 */
  | { type: 'claim_seed_aid' }
  /** SEN-C-628：在 Jasmine 那里领 1 杯 Coffee；在背包里喝 1 杯回体力。 */
  | { type: 'claim_coffee' | 'drink_coffee' }
  /** C-229：把编号为 building 的建筑挪到 x,y（新占地 x、y 最小的格）、转 rotation 个 90°。 */
  | { type: 'move_building'; building: number; x: number; y: number; rotation: number }
  /** SEN-C-800：编辑模式的 Save，这块地上挪过的建筑最终的位置和朝向、要拆的建筑，按最终布局整体判（见文件头）。 */
  | { type: 'save_layout'; moves: LayoutMove[]; demolish: number[] }
  /** SEN-C-776（R29）：在 Scott 处买这块地的下一块扩地。 */
  | { type: 'expand_land' }
  /** SEN-C-779（R33）：收这块新地的特色产线。 */
  | { type: 'collect_line' }
  /** SEN-C-507：保存穿搭；每件都要认得、已拥有（wardrobe.ts outfitRefusal）。 */
  | { type: 'save_outfit'; appearance: Appearance }
  /**
   * SEN-C-509：调试加金币，方便所有者在测试包里快速试买部件（C-497#4 第 6 题）。只有开了 DYNAMIC_FARM_DEBUG_COINS=1 的
   * 内部测试服接受（FarmContext.debug_coins）；正式服一律拒绝，路由先回 403 DEBUG_COINS_DISABLED。
   */
  | { type: 'debug_coins'; amount: number }
  /** C-224：小屋厨房的开锅、上报小游戏输入、出锅、吃菜（kitchen.ts）。 */
  | KitchenCommand
  /** C-232：码头钓鱼（fishing.ts）。 */
  | FishingCommand
  /** SEN-C-437：北滩披萨店（pizza.ts）。 */
  | PizzaCommand
  /** SEN-C-777：加工、收货、工作台、在 Scott 处买加工排队上限和自动喂料器（processing.ts）。 */
  | ProcessingCommand;

/** 命令执行时服务端核实过的上下文：本人地块编号（来自 token 查到的那一行，不来自请求体）。 */
export interface FarmContext {
  parcel_id: string;
  /** C-241：投竿种子的服务端随机来源（0 到 2^32-1，routes.ts 传密码学随机数）；不传时按地块、时间、第几竿算（fishing.ts castSeed）。 */
  cast_seed?: () => number;
  /**
   * SEN-C-848（V-2962）：正式服为 true：稀有材料、施肥零头、披萨按存档里服务端定的钥匙掷（rolls.ts，同一份存档重发同一批结果相同）。
   * 还没有钥匙的存档稀有材料不掷，施肥、披萨拒绝（NO_ROLL_KEY；路由先写入钥匙再执行，正常到不了）。不传时（本地替身、共用用例）
   * 稀有材料按地块编号、施肥零头按地块、格子、种下和施肥时刻、披萨按 pizza.ts pizzaSeed 算，客户端同一套。
   */
  keyed_rolls?: boolean;
  /** C-307：认领时间；只在存档第一次结算刷新时用来定新地前 3 天不刷。不传按下一个时段起。 */
  claimed_at?: number;
  /**
   * C-37：这块地的几何（服务端从托管数据集核对过的，geometry.ts）。有它时放建筑、挪建筑、开垦、外围采集按地块的核心区、外围、
   * 保护通道和步行保留区校验；没有（数据集已下线、没配几何来源的测试和 QA 服务）时与以前一样只管格子之间的冲突。
   */
  geometry?: ParcelGeometry;
  /**
   * C-354：服务端按 geometry 自己摆的院子格局（yard.ts planYard）。有 geometry 时必须带：放建筑、开垦不压的杂物和清杂物认的
   * 杂物都按它，不再按客户端进农场时报的；存档里已有格局的，这批命令开头换成它（没有的不写，见 applyFarmCommands）。
   */
  yard?: YardMap;
  /**
   * C-354（Q-583，所有者选 A）：认领还停在已下线的数据集（r4）上。这样的地块没有几何，放建筑、挪建筑、开垦、外围采集、清院子
   * 杂物（SPATIAL_COMMANDS）一律 DATASET_RETIRED，其它命令照旧，存档不动。当前客户端进农场时已按 Q-168 换到新数据集。
   */
  retired?: boolean;
  /**
   * SEN-C-507：玩家能穿的部件（wardrobe.ts，assets/avatar）。save_outfit 按它核部件和拥有；没有（没接部件目录的测试）时
   * save_outfit 一律 WARDROBE_UNAVAILABLE。买部件只看规则 wardrobe.prices，不用它。
   */
  wardrobe?: WardrobeCatalog;
  /** SEN-C-509：内部测试服（DYNAMIC_FARM_DEBUG_COINS=1）才为 true；不是 true 时 debug_coins 一律 DEBUG_COINS_DISABLED。 */
  debug_coins?: boolean;
}

/** 需要地块几何的命令（C-37；C-354 加清院子杂物）：路由只为这些命令去取几何。 */
export const SPATIAL_COMMANDS: readonly FarmCommand['type'][] = ['place_house', 'place_building', 'move_building', 'save_layout', 'till', 'gather', 'clear_obstacle',
  // SEN-C-776：扩地的格数和价钱按这块地的核心格算（land.ts）。
  'expand_land'];

export type FarmOutcome =
  | { ok: true; state: ParcelFarmState }
  | { ok: false; index: number; code: string; detail?: Record<string, unknown> };

/** C-751：存档的换代号；从没清过档（没有这一项、不成形）为 0。 */
export const generationOf = (state: { generation?: unknown }): number =>
  Number.isInteger(state.generation) && (state.generation as number) >= 1 && (state.generation as number) <= MAX_ID ? state.generation as number : 0;

/** 认领时的空农场：背包为空，赠品等首次进入时再发（认领和进入不是同一个动作）。 */
export function emptyFarm(): ParcelFarmState {
  return { v: FARM_STATE_VERSION, buildings: [], house: null, cleared: [], tilled: [], crops: {}, bag: {}, welcomed_at: null,
    coins: 0, sales: 0, gathered: {}, blueprints_claimed: {}, drops: [], drop_seq: 0, pail_water: 0, grants: {}, level: 1,
    board: emptyBoard(), requests_done: 0, seed_aid_day: null, kitchen: emptyKitchen() };
}

/**
 * 旧存档兼容：C-31 时期写下的地块农场没有经济字段，按开局值补上（金币 0、没卖过、没采过、没领过）；
 * C-150 之前的存档没有 buildings，按 house 补上（见 withBuildings）；C-151 之前的没有水桶次数和补发记录，按 0 次、没发过补上；
 * C-152 之前的没有等级，按 1 级补上；C-191 之前的没有委托板，按空板、0 单补上；C-197 之前的没有种子兜底记录，按没领过补上；
 * C-224 之前的没有厨房，按空厨房补上（不成形的锅丢掉）。
 * 只补缺的，不动已有字段；返回新对象，不改入参。
 */
/** SEN-C-818：存档里的 locks 读成物品 → 锁定数（1–MAX_LOCK_COUNT 的整数）；不成形的项丢掉。 */
export function locksOf(v: unknown): Record<string, number> {
  if (!v || typeof v !== 'object' || Array.isArray(v)) return {};
  return Object.fromEntries(Object.entries(v as Record<string, unknown>)
    .filter(([id, n]) => id.length >= 1 && id.length <= 64 && Number.isInteger(n) && (n as number) >= 1 && (n as number) <= MAX_LOCK_COUNT)) as Record<string, number>;
}

/** SEN-C-818：物品 id 锁了几个（没锁为 0）。 */
export const lockedOf = (s: ParcelFarmState, id: string): number => (s.locks && Object.hasOwn(s.locks, id) ? s.locks[id] : 0);

export function withEconomy(state: ParcelFarmState): ParcelFarmState {
  const s = structuredClone(state) as Partial<ParcelFarmState> & ParcelFarmState;
  withBuildings(s);
  const count = (v: unknown) => Number.isInteger(v) && (v as number) >= 0 ? v as number : 0;
  const map = (v: unknown) => v && typeof v === 'object' && !Array.isArray(v) ? v as Record<string, number> : {};
  s.coins = count(s.coins);
  s.sales = count(s.sales);
  s.gathered = map(s.gathered);
  s.blueprints_claimed = map(s.blueprints_claimed);
  // C-154 之前的存档没有掉落物：空列表、编号从 0 起；不成形的条目丢掉，编号至少是现有最大编号。
  s.drops = Array.isArray(s.drops) ? s.drops.filter(isDrop) : [];
  s.drop_seq = Math.max(count(s.drop_seq), ...s.drops.map(d => d.id));
  s.pail_water = count(s.pail_water);
  s.grants = map(s.grants);
  s.level = Number.isInteger(s.level) && s.level >= 1 ? s.level : 1;
  s.board = boardOf(s.board);
  s.requests_done = count(s.requests_done);
  s.seed_aid_day = typeof s.seed_aid_day === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(s.seed_aid_day) ? s.seed_aid_day : null;
  // SEN-C-628：没有就不补；不成形的丢掉（按没领过读）。
  if (s.coffee_at !== undefined && !isCoffeeAt(s.coffee_at)) delete s.coffee_at;
  s.kitchen = kitchenOf(s.kitchen);
  // C-232：没有就不补（旧存档原样），有就按 fishingOf 读，不成形的部分丢掉。
  if (s.fishing !== undefined) s.fishing = fishingOf(s.fishing);
  // SEN-C-437：同上，没有就不补。
  if (s.pizza !== undefined) s.pizza = pizzaOf(s.pizza);
  // SEN-C-778：同上，没有就不补；不成形的丢掉（按今天没买过读）。
  if (s.shop_bought !== undefined) {
    const b = shopBoughtOf(s.shop_bought);
    if (b) s.shop_bought = b; else delete s.shop_bought;
  }
  // C-290：有就按类、非负整数读，不成形的条目丢掉；没有就不补。
  if (s.cleared_drops !== undefined) {
    const given = map(s.cleared_drops);
    s.cleared_drops = Object.fromEntries(Object.entries(given).filter(([, n]) => Number.isInteger(n) && n >= 0));
  }
  // C-307：有就按 regrow.ts 的形状读，不成形的丢掉；没有就不补。
  regrowFieldsOf(s);
  // SEN-C-507：有就按 wardrobe.ts 的形状读，不成形的条目、穿搭丢掉；没有就不补。
  if (s.parts_bought !== undefined) s.parts_bought = partsBoughtOf(s.parts_bought);
  if (s.outfit !== undefined) {
    const outfit = parseOutfit(s.outfit);
    if (outfit) s.outfit = outfit;
    else delete s.outfit;
  }
  // SEN-C-754：有就按 skills.ts 的形状读，不成形的部分丢掉；没有就不补。
  if (s.skills !== undefined) s.skills = skillsOf(s.skills);
  // C-751：有就要是正整数，不成形的丢掉（按 0 读）；没有就不补。
  if (s.generation !== undefined && !(Number.isInteger(s.generation) && s.generation >= 1 && s.generation <= MAX_ID)) delete s.generation;
  // SEN-C-777：有就按 processing.ts 的形状读，不成形的丢掉；没有就不补。加工建筑的队同样。
  if (s.farm_upgrades !== undefined) {
    const ups = farmUpgradesOf(s.farm_upgrades);
    if (ups) s.farm_upgrades = ups;
    else delete s.farm_upgrades;
  }
  if (s.traps !== undefined) {
    const traps = trapsOf(s.traps);
    if (traps?.some(t => t)) s.traps = traps;
    else delete s.traps;
  }
  // SEN-C-780：有就按 rare.ts 的形状读，不成形的部分丢掉；没有就不补。
  if (s.rare !== undefined) s.rare = rareOf(s.rare);
  // SEN-C-848：有就要是 64 个十六进制字符，不成形的丢掉（按没有读）；没有就不补。
  if (s.roll_key !== undefined && !rollKeyOf(s)) delete s.roll_key;
  // SEN-C-857：有就要是非负整数，不成形的丢掉（按 0 读）；没有就不补。
  if (s.trap_sets !== undefined && trapSetsOf(s) !== s.trap_sets) delete s.trap_sets;
  for (const b of s.buildings) {
    if (b.jobs === undefined) continue;
    const jobs = jobsOf(b.jobs);
    if (jobs?.length) b.jobs = jobs;
    else delete b.jobs;
  }
  // SEN-C-776：有就要是 1–32 的整数，不成形的丢掉（按没买过读）；没有就不补。
  if (s.land_steps !== undefined && (landStepsOf(s) === 0 || landStepsOf(s) !== s.land_steps)) delete s.land_steps;
  if (s.land_cap !== undefined && !(Number.isInteger(s.land_cap) && s.land_cap >= 1 && s.land_cap <= MAX_CELLS)) delete s.land_cap;
  // SEN-C-779：有就按 new_plots.ts 的形状读，不成形的丢掉（按第一块地读）；没有就不补。
  if (s.bought !== undefined) {
    const bought = boughtOf(s.bought);
    if (bought) s.bought = bought;
    else delete s.bought;
  }
  if (s.other_buildings !== undefined) {
    const types: unknown = s.other_buildings;
    s.other_buildings = Array.isArray(types) ? [...new Set(types.filter((t): t is string => typeof t === 'string' && /^[a-z0-9_-]{1,64}$/.test(t)))] : [];
  }
  // SEN-C-816：有就按类型 → 正整数读，不成形的项丢掉；读完是空的就去掉。
  if (s.other_animals !== undefined) {
    const raw: unknown = s.other_animals;
    const kept = raw && typeof raw === 'object' && !Array.isArray(raw) ? Object.entries(raw as Record<string, unknown>)
      .filter(([t, n]) => /^[a-z0-9_-]{1,64}$/.test(t) && Number.isInteger(n) && (n as number) >= 1 && (n as number) <= MAX_ID) : [];
    if (kept.length) s.other_animals = Object.fromEntries(kept) as Record<string, number>;
    else delete s.other_animals;
  }
  // SEN-C-818：有就按物品 → 1–MAX_LOCK_COUNT 读，不成形的项丢掉；读完是空的就去掉。
  if (s.locks !== undefined) {
    const locks = locksOf(s.locks);
    if (Object.keys(locks).length) s.locks = locks;
    else delete s.locks;
  }
  // SEN-C-805：有就要是成形的重选记录，不成形的丢掉（按没用过读）；没有就不补。
  if (s.repick !== undefined) {
    const repick = repickOf(s.repick);
    if (repick) s.repick = repick;
    else delete s.repick;
  }
  // SEN-C-816：背包里的动物，有就按类型、每类非空的样子列表读，不成形的丢掉；读完是空的就去掉。
  const inBag = bagAnimalsOf(s.bag_animals);
  // SEN-C-600 的 stored_animals（拆掉的棚里记下、再盖同类带回的）并进背包，按记下的先后接在后面，然后去掉。
  const raw: unknown = s.stored_animals;
  if (raw && typeof raw === 'object' && !Array.isArray(raw)) {
    for (const [type, herds] of Object.entries(raw as Record<string, unknown>)) {
      if (!Array.isArray(herds)) continue;
      for (const h of herds) if (Array.isArray(h) && h.every(a => typeof a === 'string')) inBag[type] = [...(inBag[type] ?? []), ...h];
    }
  }
  delete s.stored_animals;
  if (Object.values(inBag).some(l => l.length)) s.bag_animals = Object.fromEntries(Object.entries(inBag).filter(([, l]) => l.length));
  else delete s.bag_animals;
  return s;
}

/**
 * SEN-C-776（R24）：蓝图不再是背包里的物品。旧存档背包里剩的蓝图（还没放的、C-209 和收回退回来的、井的补发）读档时记成领过这种建筑
 * 的蓝图（领取时间不知道，记 0），从背包去掉。规则里没有这张蓝图的类型不动。就地修改 s（withEconomy 之后的副本），改了返回 true。
 */
export function bagBlueprintsToClaimed(rules: ParcelRules, s: ParcelFarmState): boolean {
  let changed = false;
  for (const [type, b] of Object.entries(rules.buildings)) {
    if (!((s.bag[b.blueprint] ?? 0) > 0) || !Object.hasOwn(rules.economy.blueprints, type)) continue;
    delete s.bag[b.blueprint];
    if (!rules.economy.blueprints[type].start && !Object.hasOwn(s.blueprints_claimed, type)) s.blueprints_claimed[type] = 0;
    changed = true;
  }
  return changed;
}

/** SEN-C-776：把价钱 p 放进背包和金币（退回、补偿）；金币不超过 MAX_COINS。就地修改 s。 */
function refundPrice(s: ParcelFarmState, p: BuildingPrice): void {
  s.coins = Math.min(MAX_COINS, s.coins + p.coins);
  for (const [item, n] of Object.entries(p.materials)) s.bag[item] = (s.bag[item] ?? 0) + n;
}

/** SEN-C-776（R29）：这块地上已经用掉的格：开垦格加建筑占地（两者不重叠）。 */
export const landUsed = (s: ParcelFarmState): number => s.tilled.length + buildingCells(s).size;

/**
 * SEN-C-776（R30）：这块地的开垦区上限：有几何按几何的核心格；没有按存档里进农场时记下的 land_cap；都没有按 default_core。
 */
export function landCapOf(l: LandRules, s: ParcelFarmState, geometry?: ParcelGeometry): number {
  if (geometry) return landCap(l, geometry.core_count);
  return s.land_cap ?? landCap(l, coreCountOf(l));
}

/** SEN-C-776（R29）：这块地的开垦区格数；规则里没有 land 为 null（不限）。SEN-C-779：买来的地买下就整块开好（bought.cells）。 */
export function landAreaOf(rules: ParcelRules, s: ParcelFarmState, geometry?: ParcelGeometry): number | null {
  if (s.bought) return s.bought.cells;
  const l = rules.land;
  if (!l) return null;
  return landArea(l, landCapOf(l, s, geometry), landStepsOf(s));
}

/**
 * SEN-C-793（R29）：这块地开垦区的范围（land.ts landZone）：有地块几何、规则里有 land 时才有，否则 null（不限范围）。
 * 能开垦格 = 核心区、不在保护通道上。同一块几何按上限和买了几块记下来，不重算。
 * SEN-C-779：买来的第二、三块地买下就整块开好，范围只有一块装下 bought.cells 的底，没有扩地。
 */
export function landZoneOf(rules: ParcelRules, s: ParcelFarmState, geometry?: ParcelGeometry): LandRect[] | null {
  const l = rules.land;
  if (!l || !geometry) return null;
  const targets = s.bought ? [s.bought.cells] : landTargets(l, landCapOf(l, s, geometry), landStepsOf(s));
  const key = `${l.depth}|${targets.join(',')}`;
  let known = zones.get(geometry);
  if (!known) zones.set(geometry, known = new Map());
  let zone = known.get(key);
  if (!zone) {
    zone = landZone({ width: geometry.width, height: geometry.height, spawn: geometry.spawn,
      usable: (x, y) => { const f = flagsAt(geometry, x, y); return (f & CORE) !== 0 && (f & PATH) === 0; } }, targets, l.depth);
    known.set(key, zone);
  }
  return zone;
}
const zones = new WeakMap<ParcelGeometry, Map<string, LandRect[]>>();

/** SEN-C-776：再用 need 格会不会超出开垦区；超了返回 NO_LAND 的细节，不超（或不限）返回 null。 */
function landRefusal(rules: ParcelRules, s: ParcelFarmState, need: number, ctx?: FarmContext): Record<string, unknown> | null {
  const area = landAreaOf(rules, s, ctx?.geometry);
  if (area === null) return null;
  const used = landUsed(s);
  return used + need > area ? { need, free: Math.max(0, area - used), area } : null;
}

/**
 * SEN-C-816（设计 SEN-C-784 v5 §3，所有者 SEN-Q-1283 A；SEN-C-771 细则 5）：农场升到某一类动物开放的那一级（livestock.open.level，
 * 鸡是 2 级）时送的开局动物（livestock.animals，牛棚、羊圈不带）进背包，不住进棚；盖棚不送。名额按人算，送的不超过名额剩下的。
 * 每一级只升一次，所以只送一回；拆了再盖、收进背包再升级都不会多出来。就地修改 s。
 */
function giftAnimals(rules: ParcelRules, s: ParcelFarmState): void {
  for (const [type, b] of Object.entries(rules.buildings)) {
    const rule = b.livestock;
    if (!rule?.open || rule.open.level !== s.level) continue;
    toBag(s, type, rule.animals.slice(0, Math.max(0, animalQuota(rule) - ownedAnimals(s, type))));
  }
}

/** SEN-C-816：存档里 bag_animals 的读法：类型 → 样子列表（都是字符串），不成形的类丢掉；不改入参。 */
export function bagAnimalsOf(raw: unknown): Record<string, string[]> {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return {};
  return Object.fromEntries(Object.entries(raw as Record<string, unknown>)
    .filter(([, l]) => Array.isArray(l) && l.length > 0 && l.every(a => typeof a === 'string'))
    .map(([type, l]) => [type, [...(l as string[])]]));
}

/**
 * SEN-C-800：这座能不能拆：小屋不能（CANNOT_DEMOLISH），规则里没有这一类的不知道退什么（UNKNOWN_BUILDING）。能拆返回 null。
 * SEN-C-816：棚里有动物也能拆（动物进背包，demolish），C-800 先挡着的 HAS_ANIMALS 去掉。
 */
function demolishRefusal(rules: ParcelRules, b: BuildingState): { code: string; detail: Record<string, unknown> } | null {
  if (b.type === HOME_BUILDING) return { code: 'CANNOT_DEMOLISH', detail: { building: b.id } };
  if (!Object.hasOwn(rules.buildings, b.type)) return { code: 'UNKNOWN_BUILDING', detail: { building: b.type } };
  return null;
}

/**
 * SEN-C-800：拆掉 b 退的金币和材料（s 是拆之前的）：建筑退再盖回来的价（这块地上同种第 n 座，n = 拆之前的座数）的 economy.demolish.refund；
 * 果树不走蓝图（价钱是 0），按所有者 SEN-Q-1296 选 A 退“当时树苗价”的 economy.demolish.sapling：拆掉以后在 Jasmine 那里再买一棵这种树苗的价
 * （saplingPrice，种着的少了这一棵），四舍五入，只退金币。
 */
export function demolishBack(rules: ParcelRules, s: ParcelFarmState, b: BuildingState): BuildingPrice {
  // SEN-C-795（SEN-Q-1254 A ②）：升过级的养殖建筑，升级花的也退 1/5（按这座的等级）。
  if (!rules.buildings[b.type].sapling) return demolishRefund(rules, b.type, s.buildings.filter(x => x.type === b.type).length, b.level ?? 1);
  const price = saplingPrice(rules, { ...s, buildings: s.buildings.filter(x => x.id !== b.id) }, b.type);
  return { coins: Math.floor(price * (rules.economy.demolish?.sapling ?? 0) + 0.5 + 1e-9), materials: {} };
}

/**
 * SEN-C-776、SEN-C-800（SEN-Q-1245 细则 8、SEN-Q-1254 A）：拆掉一座：退再盖回来的价的 1/5（blueprints.ts demolishRefund，按拆之前
 * 这块地上这一类的座数；果树见 demolishBack），已经下了的产物和果树上熟了的果子进背包，正在产的那份没了；这块地上的座数少一。
 * SEN-C-816：棚里的动物全部进背包，哪怕只有 1 只（houseAnimalsToBag）。就地修改 s，先过 demolishRefusal。
 */
function demolish(rules: ParcelRules, s: ParcelFarmState, b: BuildingState, now: number): void {
  // SEN-C-777：加工建筑的队：做好的照收货进背包（给经验），正在做的那件没了，还没开始的退原料（processing.ts demolishJobs）。
  if (b.jobs) demolishJobs(rules, s, b, now);
  refundPrice(s, demolishBack(rules, s, b));
  for (const d of s.drops) if (d.building === b.id && d.ready_at <= now) s.bag[d.item] = (s.bag[d.item] ?? 0) + d.amount;
  // SEN-C-800：果树上熟了挂着的果子是做好的东西，进背包。
  const fruit = rules.buildings[b.type].fruit;
  const ripe = fruit ? fruitsHanging(rules, b, now) * fruit.amount : 0;
  if (ripe > 0) s.bag[fruit!.item] = (s.bag[fruit!.item] ?? 0) + ripe;
  houseAnimalsToBag(s, b);
  s.drops = s.drops.filter(d => d.building !== b.id);
  s.buildings = s.buildings.filter(x => x.id !== b.id);
}

/** SEN-C-816：几只 type 动物进背包（接在这一类后面）。就地修改 s。 */
function toBag(s: ParcelFarmState, type: string, looks: string[]): void {
  if (!looks.length) return;
  s.bag_animals = { ...s.bag_animals, [type]: [...(s.bag_animals?.[type] ?? []), ...looks] };
}

/**
 * SEN-C-816（SEN-Q-1254 A，设计 SEN-C-784 §6）：拆掉一座养殖棚（拆除、换数据集、C-209 拆旧棚，以后第二、三块地被收回或放弃也走这里）
 * 时，里面的动物全部进背包，哪怕只有 1 只。就地修改 s。
 */
export function houseAnimalsToBag(s: ParcelFarmState, b: BuildingState): void {
  if (Array.isArray(b.animals)) toBag(s, b.type, b.animals);
}

/** SEN-C-816：这一种动物你一共有几只（这块地上同种棚里的、别的地块上的 other_animals 加背包里的；名额按它算）。 */
export function ownedAnimals(s: ParcelFarmState, type: string): number {
  return s.buildings.filter(b => b.type === type).reduce((n, b) => n + (b.animals?.length ?? 0), 0) + (s.other_animals?.[type] ?? 0)
    + (s.bag_animals?.[type]?.length ?? 0);
}

const isDrop = (d: unknown): d is DropState => {
  const x = d as DropState;
  const n = (v: unknown) => Number.isInteger(v) && (v as number) >= 0;
  return Boolean(x) && typeof x === 'object' && n(x.id) && x.id > 0 && typeof x.item === 'string' && n(x.amount) && x.amount > 0
    && n(x.building) && n(x.animal) && n(x.spot) && Number.isFinite(x.ready_at);
};

/**
 * C-150 之前的存档只有 house：转成 buildings 里 id 为 1 的一栋 cottage，位置、朝向、占地、模型和建成时间原样。
 * 有 buildings 就以它为准，house 按它重算成那栋 cottage 的镜像。就地修改 s。
 */
function withBuildings(s: Partial<ParcelFarmState> & ParcelFarmState): void {
  if (!Array.isArray(s.buildings)) s.buildings = s.house ? [{ id: 1, type: HOME_BUILDING, ...s.house }] : [];
  s.house = homeOf(s.buildings);
}

/** buildings 里第一栋 cottage 去掉 id 和类型，即旧存档的 house；没有为 null。 */
export function homeOf(buildings: BuildingState[]): HouseState | null {
  const home = buildings.find(b => b.type === HOME_BUILDING);
  if (!home) return null;
  const { id: _id, type: _type, ...house } = home;
  return house;
}

/** 首次进入自家地块：发一次 welcome_gift。已经发过返回 null（重开、重试都不重发）。 */
export function welcome(rules: ParcelRules, state: ParcelFarmState, now: number): ParcelFarmState | null {
  if (state.welcomed_at !== null) return null;
  const s = withEconomy(state);
  for (const [id, n] of Object.entries(rules.welcome_gift)) s.bag[id] = (s.bag[id] ?? 0) + n;
  s.welcomed_at = now;
  return s;
}

/**
 * 一次性补发（C-151）：rules.grants 里存档还没记下的，各发一次并记下发放时间；新玩家在首次进入时和赠品一起拿到，
 * 老玩家下次进入时拿到。gift 是这次发的物品合计。返回新对象，不改入参。
 * C-231：rules.building_grants 里还没记下的也在这里记下；农场这时有那类建筑（地上盖着，或它的蓝图买过）才发，没有的只记不发，
 * 以后盖了也不再发（已有牛棚的老存档送 10 根玉米）。什么都没记下返回 null；只记不发时 gift 为 {}，存档照样要写回。
 */
export function grant(rules: ParcelRules, state: ParcelFarmState, now: number): { state: ParcelFarmState; gift: Record<string, number> } | null {
  const s = withEconomy(state);
  const gift: Record<string, number> = {};
  const give = (items: Record<string, number>) => {
    for (const [item, n] of Object.entries(items)) {
      s.bag[item] = (s.bag[item] ?? 0) + n;
      gift[item] = (gift[item] ?? 0) + n;
    }
  };
  let noted = false;
  for (const [id, items] of Object.entries(rules.grants)) {
    if (Object.hasOwn(s.grants, id)) continue;
    give(items);
    s.grants[id] = now;
    noted = true;
  }
  for (const [id, rule] of Object.entries(rules.building_grants ?? {})) {
    if (Object.hasOwn(s.grants, id)) continue;
    if (ownsBuilding(rules, s, rule.building)) give(rule.items);
    s.grants[id] = now;
    noted = true;
  }
  return noted ? { state: s, gift } : null;
}

/**
 * 农场有没有这类建筑（C-231）：地上盖着一栋，或者它的蓝图已经领过（C-209 拆掉退回、还没重新摆的也算）。
 * SEN-C-776：蓝图按类型记在 blueprints_claimed；开局就有的蓝图不算“有”（不记存档）。
 */
export function ownsBuilding(rules: ParcelRules, s: ParcelFarmState, type: string): boolean {
  // SEN-C-779：玩家别的地块上盖着的也算（存储层读出时记在 other_buildings）。
  if (s.buildings.some(b => b.type === type) || s.other_buildings?.includes(type)) return true;
  return Object.hasOwn(s.blueprints_claimed, type);
}

/**
 * 换到新数据集（C-136，Q-168 rebase）：新数据集里同一块地是另一套格子，按格子记的进度放不上去，清空；
 * 和格子无关的保留。清空的是建筑、已清障碍、已开垦、作物和采集记录（采集冷却）；在地里的作物（不论熟没熟）
 * 每棵退一颗它的种子，每栋建筑退一张它那类的蓝图（C-150），可以重新盖。SEN-C-776：蓝图领过一直能建，改成按类型退回这块地上
 * 这几座一共花的金币和材料（重新盖正好够）；扩地（land_steps）保留。地上的掉落物（C-154）随建筑清空：已经下了的进背包，
 * 还没下的退回喂它的饲料。背包其余物品、金币、卖出次数、已领蓝图、赠品记录和农场等级（C-152）不动。
 * 规则里已没有的作物、建筑类型不知道该退什么，不退。返回新对象，不改入参。
 */
export function rebaseFarm(rules: ParcelRules, state: ParcelFarmState, now: number): ParcelFarmState {
  const s = withEconomy(state);
  for (const crop of Object.values(s.crops)) {
    const seed = rules.crops[crop.crop]?.seed;
    if (seed) s.bag[seed] = (s.bag[seed] ?? 0) + 1;
  }
  const counts = new Map<string, number>();
  for (const b of s.buildings) {
    // SEN-C-777：加工建筑的队：做好的进背包，没做好的退原料。
    if (b.jobs) refundJobs(rules, s, b, now);
    if (!Object.hasOwn(rules.buildings, b.type)) continue;
    counts.set(b.type, (counts.get(b.type) ?? 0) + 1);
    // SEN-C-816：棚里的动物进背包（SEN-C-600 起买过的不丢）。
    houseAnimalsToBag(s, b);
    // SEN-C-775：果树换数据集时树苗退回背包（果树不收 ×1.25 的价钱，buildingsCost 是 0）。
    if (rules.buildings[b.type].sapling) s.bag[rules.buildings[b.type].blueprint] = (s.bag[rules.buildings[b.type].blueprint] ?? 0) + 1;
  }
  for (const [type, n] of counts) refundPrice(s, buildingsCost(rules, type, n));
  // SEN-C-795：升过级的，升级花的也原样退回（重新盖了再升正好够）。
  for (const b of s.buildings) {
    const l = Object.hasOwn(rules.buildings, b.type) ? rules.buildings[b.type].livestock : undefined;
    if (l) refundPrice(s, upgradesCost(l, houseLevelOf(l, b)));
  }
  for (const d of s.drops) {
    const b = s.buildings.find(x => x.id === d.building);
    const rule = b && Object.hasOwn(rules.buildings, b.type) ? rules.buildings[b.type].livestock : undefined;
    // 已经下了的照样归玩家；没下的退喂它的饲料（C-181：喂一次几个就退几个；规则里已没有这类建筑就不知道退什么，不退）。
    if (d.ready_at <= now || rule === undefined) s.bag[d.item] = (s.bag[d.item] ?? 0) + d.amount;
    else s.bag[rule.feed] = (s.bag[rule.feed] ?? 0) + (rule.feed_amount ?? 1);
  }
  s.drops = [];
  s.buildings = [];
  s.house = null;
  s.cleared = [];
  s.tilled = [];
  s.crops = {};
  s.gathered = {};
  // C-307：格局和刷出来的东西都是按格子记的，换了数据集就清空（客户端进新数据集时重新报格局）；结算进度保留。
  delete s.yard;
  delete s.wild;
  delete s.idle;
  return s;
}

/**
 * SEN-C-779 放弃一块买来的地（所有者 SEN-Q-1254 选 A，细则 8、9）：地上每座建筑按拆掉算（同一种一座座拆，每座退再盖回来的价的
 * demolish.refund，所以合计和一座座拆掉一样），已下的产物进背包、正在产的那份没了，棚里的动物进背包（SEN-C-816）；加工建筑的队
 * 也照拆掉（SEN-C-777 demolishJobs：做好的进背包，正在做的那件没了，还没开始的退原料）；作物、果树
 * 不赔；地价退 new_plots.refund。返回新的扁平农场（只有人身上的东西有用，地本身由存储层去掉）和退的金币、材料合计。不改入参。
 */
export function abandonPlotFarm(rules: ParcelRules, state: ParcelFarmState, now: number): { state: ParcelFarmState; refund: BuildingPrice } {
  const s = withEconomy(state);
  const back: BuildingPrice = { coins: 0, materials: {} };
  const add = (p: { coins: number; materials?: Record<string, number>; items?: Record<string, number> }) => {
    back.coins += p.coins;
    for (const [item, n] of Object.entries(p.materials ?? p.items ?? {})) back.materials[item] = (back.materials[item] ?? 0) + n;
  };
  const counts = new Map<string, number>();
  for (const b of s.buildings) {
    // SEN-C-777：加工建筑的队照拆掉算（demolishJobs）：做好的进背包、给经验，正在做的那件没了，还没开始的退原料。
    if (b.jobs) demolishJobs(rules, s, b, now);
    if (!Object.hasOwn(rules.buildings, b.type)) continue;
    counts.set(b.type, (counts.get(b.type) ?? 0) + 1);
    // SEN-C-816：棚里的动物进背包（哪怕只有 1 只），取代记下再盖带回。
    houseAnimalsToBag(s, b);
  }
  for (const [type, n] of counts) for (let k = n; k >= 1; k--) add(demolishRefund(rules, type, k));
  // SEN-C-795（SEN-Q-1254 A ②）：升过级的，升级花的也按拆掉退 1/5。
  for (const b of s.buildings) if (Object.hasOwn(rules.buildings, b.type)) add(upgradeRefund(rules, b.type, b.level ?? 1));
  for (const d of s.drops) if (d.ready_at <= now) s.bag[d.item] = (s.bag[d.item] ?? 0) + d.amount;
  if (s.bought) add(plotRefund(rules, s.bought));
  refundPrice(s, back);
  s.drops = [];
  s.buildings = [];
  s.house = null;
  s.crops = {};
  return { state: s, refund: back };
}

/**
 * C-209：C-202 之前盖下的建筑，规则里这一类现在写了缺口、它自己没有（SEN-C-192 时期 8×6 的牛棚），按现在的规则会画成新模型、
 * 伸到旁边的地和建筑上。读档时拆掉它，东西退给玩家，玩家按新占地重新摆：退一张它的蓝图和盖它要的材料（按现在的规则，重新盖正好够；
 * SEN-C-776 起蓝图领过一直能建，退第一座的金币和材料）；
 * 它的动物进背包（SEN-C-816）；它地上的掉落物不论下没下都按产物进背包，喂过的不白喂。掉落物编号不回退。
 * 读档、命令、进入都先过一遍（结果不随时间变，读出来的就是写回去的）；就地修改 s（withEconomy 之后的副本），拆了返回 true。
 * SEN-C-776：同一处把旧存档背包里的蓝图记成领过（bagBlueprintsToClaimed），改了也返回 true。
 */
export function retireDraftBuildings(rules: ParcelRules, s: ParcelFarmState): boolean {
  const moved = bagBlueprintsToClaimed(rules, s);
  const draft = (b: BuildingState): boolean => Object.hasOwn(rules.buildings, b.type) && Boolean(rules.buildings[b.type].cutouts?.length)
    && !b.cutouts?.length;
  const gone = s.buildings.filter(draft);
  if (!gone.length) return moved;
  for (const b of gone) {
    refundPrice(s, buildingPrice(rules, b.type, 0));
    if (Object.hasOwn(rules.economy.blueprints, b.type) && !rules.economy.blueprints[b.type].start) s.blueprints_claimed[b.type] ??= 0;
    for (const d of s.drops.filter(x => x.building === b.id)) s.bag[d.item] = (s.bag[d.item] ?? 0) + d.amount;
    // SEN-C-816：它的动物进背包（和拆掉一样）。
    houseAnimalsToBag(s, b);
  }
  const ids = new Set(gone.map(b => b.id));
  s.drops = s.drops.filter(d => !ids.has(d.building));
  s.buildings = s.buildings.filter(b => !ids.has(b.id));
  s.house = homeOf(s.buildings);
  return true;
}

const coord = (v: unknown): v is number => Number.isInteger(v) && (v as number) >= 0 && (v as number) < MAX_COORD;

/** "x,y" 的规范写法（无前导零、无空格）才收，避免同一格两种写法各占一行。 */
export function parseCell(v: unknown): [number, number] | null {
  if (typeof v !== 'string') return null;
  const m = /^(0|[1-9]\d{0,3}),(0|[1-9]\d{0,3})$/.exec(v);
  if (!m) return null;
  const x = Number(m[1]), y = Number(m[2]);
  return coord(x) && coord(y) ? [x, y] : null;
}

/** 请求体里的命令只做形状检查；语义检查在 applyFarmCommands 里。 */
export function parseFarmCommands(raw: unknown): FarmCommand[] | null {
  if (!Array.isArray(raw) || raw.length < 1 || raw.length > MAX_BATCH) return null;
  const out: FarmCommand[] = [];
  for (const c of raw as Record<string, unknown>[]) {
    if (!c || typeof c !== 'object') return null;
    switch (c.type) {
      case 'draw_water':
        if (!Number.isInteger(c.building) || (c.building as number) < 1 || (c.building as number) > 2 ** 30) return null;
        out.push({ type: 'draw_water', building: c.building as number });
        break;
      case 'place_house':
        if (!coord(c.x) || !coord(c.y) || (c.rotation !== undefined && ![0, 1, 2, 3].includes(c.rotation as number))) return null;
        out.push({ type: 'place_house', x: c.x, y: c.y, rotation: (c.rotation as number | undefined) ?? 0 });
        break;
      case 'place_building':
        if (typeof c.building !== 'string' || c.building.length > 64 || !coord(c.x) || !coord(c.y)
          || (c.rotation !== undefined && ![0, 1, 2, 3].includes(c.rotation as number))) return null;
        out.push({ type: 'place_building', building: c.building, x: c.x, y: c.y, rotation: (c.rotation as number | undefined) ?? 0 });
        break;
      case 'clear_obstacle':
        if (!parseCell(c.cell) || (c.role !== undefined && (typeof c.role !== 'string' || !/^[a-z0-9_-]{1,64}$/.test(c.role)))) return null;
        out.push(c.role === undefined ? { type: 'clear_obstacle', cell: c.cell as string } : { type: 'clear_obstacle', cell: c.cell as string, role: c.role });
        break;
      case 'till': case 'harvest': case 'water':
        if (!parseCell(c.cell)) return null;
        out.push({ type: c.type, cell: c.cell as string });
        break;
      case 'clear_wild':
        if (!parseCell(c.cell) || typeof c.kind !== 'string' || !/^[a-z0-9_-]{1,64}$/.test(c.kind)) return null;
        out.push({ type: 'clear_wild', cell: c.cell as string, kind: c.kind });
        break;
      case 'flatten':
        if (!parseCell(c.cell) || (c.crop !== undefined && typeof c.crop !== 'boolean')) return null;
        out.push(c.crop === undefined ? { type: 'flatten', cell: c.cell as string } : { type: 'flatten', cell: c.cell as string, crop: c.crop });
        break;
      case 'sow':
        if (!parseCell(c.cell) || typeof c.crop !== 'string' || c.crop.length > 64) return null;
        out.push({ type: 'sow', cell: c.cell as string, crop: c.crop });
        break;
      case 'sell':
        if (typeof c.item !== 'string' || c.item.length > 64 || !Number.isInteger(c.count) || (c.count as number) < 1 || (c.count as number) > MAX_SELL_COUNT) return null;
        out.push({ type: 'sell', item: c.item, count: c.count as number });
        break;
      case 'set_lock':
        if (typeof c.item !== 'string' || c.item.length < 1 || c.item.length > 64 || !Number.isInteger(c.count) || (c.count as number) < 0
          || (c.count as number) > MAX_LOCK_COUNT) return null;
        out.push({ type: 'set_lock', item: c.item, count: c.count as number });
        break;
      case 'buy':
        // 只取物品、个数和在哪个摊买（SEN-C-778，可不带）；请求里的 price 等其它字段不进命令（单价只看服务端配置）。
        if (typeof c.item !== 'string' || c.item.length > 64 || !Number.isInteger(c.count) || (c.count as number) < 1 || (c.count as number) > MAX_BUY_COUNT) return null;
        if (c.shop !== undefined && (typeof c.shop !== 'string' || !/^[a-z][a-z0-9_]{0,63}$/.test(c.shop))) return null;
        out.push(c.shop === undefined ? { type: 'buy', item: c.item, count: c.count as number } : { type: 'buy', item: c.item, count: c.count as number, shop: c.shop });
        break;
      case 'gather': {
        if (typeof c.object !== 'string' || c.object.length > 256) return null;
        // C-37：站的位置（网格格坐标）；不带的旧客户端按规则 require_position 决定收不收。
        const at = c.at;
        if (at !== undefined && !(Array.isArray(at) && at.length === 2 && at.every(v => typeof v === 'number' && Number.isFinite(v) && v >= 0 && v < MAX_COORD)))
          return null;
        out.push(at === undefined ? { type: 'gather', object: c.object } : { type: 'gather', object: c.object, at: [at[0], at[1]] });
        break;
      }
      case 'claim_blueprint':
        if (typeof c.blueprint !== 'string' || c.blueprint.length > 64) return null;
        out.push({ type: 'claim_blueprint', blueprint: c.blueprint });
        break;
      case 'feed':
        if (!Number.isInteger(c.building) || (c.building as number) < 1 || (c.building as number) > MAX_ID
          || (c.count !== undefined && !(Number.isInteger(c.count) && (c.count as number) >= 1 && (c.count as number) <= MAX_FEED_COUNT))) return null;
        out.push(c.count === undefined ? { type: 'feed', building: c.building as number } : { type: 'feed', building: c.building as number, count: c.count as number });
        break;
      case 'buy_animal': case 'pick_fruit': case 'place_animal': case 'stow_animal': case 'upgrade_building':
        if (!Number.isInteger(c.building) || (c.building as number) < 1 || (c.building as number) > MAX_ID) return null;
        out.push({ type: c.type, building: c.building as number });
        break;
      case 'fertilize':
        if (!parseCell(c.cell)) return null;
        out.push({ type: 'fertilize', cell: c.cell as string });
        break;
      case 'pick_up':
        if (!Number.isInteger(c.drop) || (c.drop as number) < 1 || (c.drop as number) > MAX_ID) return null;
        out.push({ type: 'pick_up', drop: c.drop as number });
        break;
      case 'upgrade_farm': case 'claim_seed_aid': case 'claim_coffee': case 'drink_coffee': case 'expand_land': case 'collect_line':
        out.push({ type: c.type });
        break;
      case 'move_building':
        if (!Number.isInteger(c.building) || (c.building as number) < 1 || (c.building as number) > MAX_ID || !coord(c.x) || !coord(c.y)
          || ![0, 1, 2, 3].includes(c.rotation as number)) return null;
        out.push({ type: 'move_building', building: c.building as number, x: c.x, y: c.y, rotation: c.rotation as number });
        break;
      case 'save_layout': {
        // SEN-C-800：每座建筑最多出现一次（挪和拆不能同时有），至少改了一处。
        const id = (v: unknown): v is number => Number.isInteger(v) && (v as number) >= 1 && (v as number) <= MAX_ID;
        if (!Array.isArray(c.moves) || !Array.isArray(c.demolish) || c.moves.length + c.demolish.length < 1
          || c.moves.length > MAX_BUILDINGS || c.demolish.length > MAX_BUILDINGS) return null;
        const moves: LayoutMove[] = [];
        for (const m of c.moves as Record<string, unknown>[]) {
          if (!m || typeof m !== 'object' || !id(m.building) || !coord(m.x) || !coord(m.y) || ![0, 1, 2, 3].includes(m.rotation as number)) return null;
          moves.push({ building: m.building, x: m.x, y: m.y, rotation: m.rotation as number });
        }
        if (!c.demolish.every(id)) return null;
        const ids = [...moves.map(m => m.building), ...c.demolish];
        if (new Set(ids).size !== ids.length) return null;
        out.push({ type: 'save_layout', moves, demolish: [...c.demolish] });
        break;
      }
      case 'accept_request': case 'deliver_request': case 'drop_request':
        if (!Number.isInteger(c.request) || (c.request as number) < 1 || (c.request as number) > MAX_ID) return null;
        out.push({ type: c.type, request: c.request as number });
        break;
      case 'save_outfit': {
        const appearance = parseOutfit(c.appearance);
        if (!appearance) return null;
        out.push({ type: 'save_outfit', appearance });
        break;
      }
      case 'debug_coins':
        if (!Number.isInteger(c.amount) || (c.amount as number) < 1 || (c.amount as number) > MAX_DEBUG_COINS) return null;
        out.push({ type: 'debug_coins', amount: c.amount as number });
        break;
      default: {
        // C-224：厨房命令；C-232：钓鱼命令；SEN-C-437：披萨店命令；SEN-C-777：加工命令（形状检查在 kitchen.ts / fishing.ts / pizza.ts /
        // processing.ts）。
        const k = parseKitchenCommand(c) ?? parseFishingCommand(c) ?? parsePizzaCommand(c) ?? parseProcessingCommand(c);
        if (!k) return null;
        out.push(k);
      }
    }
  }
  return out;
}

/**
 * 外围物件编号（与客户端 C-60 共用）：`<地块编号>:<外围配方版本>:<模型名>:<x>,<y>:<序号>`，例如
 * `p-3512001:outer-groves-v2:wild_pz_tree_20:41,7:0`。x,y 是物件原点所在的地块本地网格格子（与开垦格同一网格），
 * 序号是同一格同一模型的物件按配方摆放顺序的 0 起编号（通常为 0）。
 */
export interface OuterObjectId { parcel_id: string; recipe_version: string; model: string; cell: string; ordinal: number }
const OBJECT_RE = /^(p-[A-Za-z0-9_*-]{1,98}):([a-z0-9_-]{1,64}):([a-z0-9_-]{1,64}):((?:0|[1-9]\d{0,3}),(?:0|[1-9]\d{0,3})):(0|[1-9]\d?)$/;
export function parseObjectId(v: unknown): OuterObjectId | null {
  if (typeof v !== 'string') return null;
  const m = OBJECT_RE.exec(v);
  if (!m || !parseCell(m[4])) return null;
  return { parcel_id: m[1], recipe_version: m[2], model: m[3], cell: m[4], ordinal: Number(m[5]) };
}
export const objectId = (o: OuterObjectId): string => `${o.parcel_id}:${o.recipe_version}:${o.model}:${o.cell}:${o.ordinal}`;

type Placed = { x: number; y: number; width: number; depth: number; rotation: number; cutouts?: Cutout[] };
/** 建筑占地的外框右下角（含）；转 90°/270° 时宽深互换。 */
function farCorner(h: Placed): [number, number] {
  const [w, d] = h.rotation % 2 ? [h.depth, h.width] : [h.width, h.depth];
  return [h.x + w - 1, h.y + d - 1];
}

/**
 * 建筑占的格，"x,y"：外框里去掉缺口（C-202）。自身坐标 [cx, cz]（原点在后左角，z 向入口）转到格子上：
 * 不转时入口一排是格 y 最小的一排（客户端 farm_building.gd 的 apron 同一转法）。
 */
function footprint(h: Placed): string[] {
  const { width: w, depth: d } = h;
  return ownCells(w, d, h.cutouts).map(([cx, cz]) => {
    const [dx, dy] = [[cx, d - 1 - cz], [cz, cx], [w - 1 - cx, cz], [d - 1 - cz, w - 1 - cx]][h.rotation % 4];
    return `${h.x + dx},${h.y + dy}`;
  });
}

/** 所有建筑占的格；except 是不算在内的那栋（C-229 移动时它自己）。 */
export const buildingCells = (s: ParcelFarmState, except?: number): Set<string> =>
  new Set(s.buildings.filter(b => b.id !== except).flatMap(footprint));

/**
 * C-307：刷新和空耕地退回结算到 now（regrow.ts settleRegrow）。parcelId 是掷数用的地块编号；claimedAt 见 FarmContext。
 * 买来的地（SEN-C-779）不结算。
 * 就地修改 s（withEconomy 之后的副本），改了返回 true。
 */
export function settleFarm(rules: ParcelRules, s: ParcelFarmState, now: number, parcelId: string, claimedAt?: number): boolean {
  // SEN-C-779（R34）：第二、三块地不刷杂草、耕地不退回。
  if (s.bought) return false;
  return settleRegrow(rules, s, now, parcelId, buildingCells(s), claimedAt);
}

/** 格子在哪栋建筑下面。 */
const underBuilding = (s: ParcelFarmState, cell: string): boolean => buildingCells(s).has(cell);

/** 格子 cells 里已被其它建筑占的，"x,y" 按字符串排序；except 是不算在内的那栋。 */
function overlapped(s: ParcelFarmState, cells: string[], except?: number): string[] {
  const under = buildingCells(s, except);
  return cells.filter(cell => under.has(cell)).sort();
}

/**
 * 一栋建筑能不能放在它记的位置、朝向上（place_building 和 C-229 move_building 共用）：外框不出格子上限（OUT_OF_BOUNDS），
 * 不压别的建筑（BUILDING_OVERLAP，移动时不算它自己 except），不压开垦格和作物（CELL_OCCUPIED）。能放返回 null。
 */
function spotRefusal(rules: ParcelRules, s: ParcelFarmState, building: Placed, except?: number, ctx?: FarmContext): { code: string; detail?: Record<string, unknown> } | null {
  const [x1, y1] = farCorner(building);
  if (x1 >= MAX_COORD || y1 >= MAX_COORD) return { code: 'OUT_OF_BOUNDS' };
  const f = footprint(building);
  // C-37：先看在不在核心区（同客户端 OUTSIDE 在 TAKEN 之前）；SEN-C-793：再看在不在开垦区（同客户端 OUTSIDE_LAND）。
  if (ctx?.geometry) {
    const outside = groundRefusal(rules, s, ctx, f);
    if (outside?.code === 'NOT_CORE' || outside?.code === 'OUTSIDE_LAND') return outside;
  }
  const overlap = overlapped(s, f, except);
  if (overlap.length) return { code: 'BUILDING_OVERLAP', detail: { cells: overlap } };
  const mine = new Set(f);
  // C-307：刷出来的东西也不能压（先清掉）。
  const covered = [...s.tilled, ...Object.keys(s.crops), ...Object.keys(s.wild ?? {})].filter(cell => mine.has(cell));
  if (covered.length) return { code: 'CELL_OCCUPIED', detail: { cells: [...new Set(covered)].sort() } };
  return groundRefusal(rules, s, ctx, f);
}

/**
 * C-37（Q-40 住宅、Q-39 开垦）：cells 能不能拿来盖建筑或开垦，只在服务端有这块地的几何时查：都在核心区（NOT_CORE），
 * 不压没清的院子原有杂物（OBSTACLE，清过的不算；C-354 起按服务端摆的 ctx.yard，不按存档里客户端报的），
 * 不在保护通道上（ON_PATH）。SEN-C-793（R29）：规则里有 land 时还要在开垦区的范围里（OUTSIDE_LAND，landZoneOf）。
 * 顺序同客户端（farm_building.gd reason、parcel_space.gd till_refusal：先核心区、再开垦区、再占用、再通道）。能用返回 null。
 */
function groundRefusal(rules: ParcelRules, s: ParcelFarmState, ctx: FarmContext | undefined, cells: string[]): { code: string; detail?: Record<string, unknown> } | null {
  const geometry = ctx?.geometry;
  if (!geometry) return null;
  const outside = cells.filter(cell => !(cellFlags(geometry, cell) & CORE));
  if (outside.length) return { code: 'NOT_CORE', detail: { cells: outside.sort() } };
  const zone = landZoneOf(rules, s, geometry);
  if (zone) {
    const away = cells.filter(cell => { const [x, y] = cell.split(',').map(Number); return !inLandZone(zone, x, y); });
    if (away.length) return { code: 'OUTSIDE_LAND', detail: { cells: away.sort() } };
  }
  const props = obstacleCells(s, ctx!.yard);
  const blocked = cells.filter(cell => props.has(cell));
  if (blocked.length) return { code: 'OBSTACLE', detail: { cells: blocked.sort() } };
  const path = cells.filter(cell => cellFlags(geometry, cell) & PATH);
  if (path.length) return { code: 'ON_PATH', detail: { cells: path.sort() } };
  return null;
}

/**
 * 一批命令全部成功才生效；任一失败整批不变，返回失败的序号。
 * ctx 是服务端从 token 查到的本人地块；没有 ctx 时采集一律按不是自家物件拒绝。
 * 体力先结算到 now；每条命令先做它自己的检查，再看体力够不够（NO_ENERGY 带 need / have / next_in），够了才改存档。
 * 委托板（C-191）在第一条命令前补到 now，整批成功后再补一次（交完的格子立即补上）。
 */
export function applyFarmCommands(rules: ParcelRules, state: ParcelFarmState, commands: FarmCommand[], now: number, ctx?: FarmContext): FarmOutcome {
  const s = withEconomy(state);
  retireDraftBuildings(rules, s);
  const eco = rules.economy;
  settleEnergy(rules, s, now);
  settleBoard(rules, s, now);
  // C-354：有地块几何时放建筑、开垦、清杂物按服务端摆的格局核对。存档里已有格局（0.4.8 起的客户端报过，资源刷新按它算）的
  // 换成服务端的；没有的（0.4.7 及更早的客户端，C-307：没报过格局的存档不刷新）不写进去，免得旧客户端的存档开始刷新。
  if (ctx?.geometry) {
    if (!ctx.yard) throw new Error('FarmContext.geometry without its yard');
    if (s.yard && JSON.stringify(s.yard) !== JSON.stringify(ctx.yard)) s.yard = parseYard(ctx.yard)!;
  }
  // C-307：刷新和空耕地退回补到 now（地块编号来自 token 查到的那一行；没有 ctx 时不刷）。
  if (ctx) settleFarm(rules, s, now, ctx.parcel_id, ctx.claimed_at);
  // SEN-C-437：过期没交的披萨订单按过期收店（SEN-C-478 起不退体力）。
  settlePizza(rules, s, now);
  // SEN-C-780（R41、V-2962）：稀有材料的掷数（rare.ts）：存档里的盐和掷过的次数，同一份存档上可以复现；没有盐时按地块编号。
  // SEN-C-848：正式服的钥匙（rolls.ts）；本地替身、共用用例没有。
  const key = ctx?.keyed_rolls ? rollKeyOf(s) : undefined;
  const rare: RareRoll = { parcel: ctx?.parcel_id ?? '', ...(ctx?.keyed_rolls ? { keyed: true } : {}) };
  for (const [index, c] of commands.entries()) {
    const fail = (code: string, detail?: Record<string, unknown>): FarmOutcome => ({ ok: false, index, code, ...(detail ? { detail } : {}) });
    const cost = energyCost(rules, c, s.bag);
    /** 体力够这条命令就扣掉并返回 null，不够返回拒绝。 */
    const pay = (): FarmOutcome | null => {
      if (cost <= 0) return null;
      const have = s.energy!.value;
      if (have < cost) return fail('NO_ENERGY', { need: cost, have, next_in: nextTickIn(rules, s, now) });
      spendEnergy(rules, s, now, cost);
      return null;
    };
    let refused: FarmOutcome | null = null;
    if (ctx?.retired && SPATIAL_COMMANDS.includes(c.type)) return fail('DATASET_RETIRED');
    switch (c.type) {
      case 'place_house': case 'place_building': {
        // C-37：有地块几何时整栋要在核心区、不压原有杂物和保护通道（groundRefusal）；“不把别的格子和出生点隔断”和养殖建筑门前
        // 留空（apron）仍由客户端判断（farm_building.gd），它们要外围物件的占位，服务端没有。
        const type = c.type === 'place_house' ? HOME_BUILDING : c.building;
        const rule = Object.hasOwn(rules.buildings, type) ? rules.buildings[type] : undefined;
        if (!rule) return fail('UNKNOWN_BUILDING', { building: type });
        // C-152：每类的上限随农场等级（井 3 级 2 口、5 级 3 口）。SEN-C-779：家只在第一块地，买来的地上不能盖小屋。
        const most = type === HOME_BUILDING && s.bought ? 0 : buildingMax(rules, type, s.level);
        if (s.buildings.filter(b => b.type === type).length >= most)
          return c.type === 'place_house' ? fail('HOUSE_PLACED') : fail('BUILDING_LIMIT', { building: type, max: most });
        if (s.buildings.length >= MAX_BUILDINGS) return fail('BUILDING_LIMIT', { max: MAX_BUILDINGS });
        // SEN-C-775（R14）：果树不走蓝图：要背包里的树苗（种下扣掉），种植到 sapling.farming（升级送的也一样，C-775#48）。
        if (rule.sapling) {
          if (!(s.bag[rule.blueprint] > 0)) return fail('NO_BLUEPRINT', { item: rule.blueprint });
          const farming = skillLevel(rules, s, 'farming');
          if (farming < rule.sapling.farming) return fail('SKILL_LOW', { skill: 'farming', level: farming, need: rule.sapling.farming });
        } else if (!blueprintOwned(rules, s.blueprints_claimed, type)) return fail('NO_BLUEPRINT', { item: rule.blueprint });
        // SEN-C-776（R29）：开垦区放得下这栋的占地（缺口不算）。
        const fits = landRefusal(rules, s, ownCells(rule.width, rule.depth, rule.cutouts).length, ctx);
        if (fits) return fail('NO_LAND', fits);
        // SEN-C-776（R27、R28）：这块地上同种第 n 座的价钱，先材料（按规则先后）后金币；不够就拒绝，什么都不扣。
        const price = buildingPrice(rules, type, s.buildings.filter(b => b.type === type).length);
        for (const [item, need] of Object.entries(price.materials))
          if ((s.bag[item] ?? 0) < need) return fail('NOT_ENOUGH', { item, have: s.bag[item] ?? 0, need });
        if (s.coins < price.coins) return fail('NOT_ENOUGH_COINS', { coins: s.coins, need: price.coins });
        const id = s.buildings.reduce((m, b) => Math.max(m, b.id), 0) + 1;
        const building: BuildingState = { id, type, model: rule.model, x: c.x, y: c.y, width: rule.width, depth: rule.depth,
          rotation: c.rotation ?? 0, built_at: now };
        // SEN-C-816（SEN-C-771 细则 5）：养殖棚盖下都是空的，不送动物；从背包放进去（升级送的鸡在背包里，giftAnimals）。
        if (rule.livestock) building.animals = [];
        if (rule.cutouts?.length) building.cutouts = rule.cutouts.map(r => [...r] as Cutout);
        if (rule.fruit) building.fruit_day = dayIndex(rules, now);
        const spot = spotRefusal(rules, s, building, undefined, ctx);
        if (spot) return fail(spot.code, spot.detail);
        for (const [item, need] of Object.entries(price.materials)) take(s.bag, item, need);
        s.coins -= price.coins;
        if (rule.sapling) take(s.bag, rule.blueprint, 1);
        s.buildings.push(building);
        s.house = homeOf(s.buildings);
        break;
      }
      case 'move_building': {
        // C-229：挪到新位置、新朝向；不算它自己原来的格。动物、掉落物（按落点随建筑走）、计时、建成时间不变。
        const b = s.buildings.find(x => x.id === c.building);
        if (!b) return fail('NO_BUILDING', { building: c.building });
        const moved = { ...b, x: c.x, y: c.y, rotation: c.rotation };
        const spot = spotRefusal(rules, s, moved, b.id, ctx);
        if (spot) return fail(spot.code, spot.detail);
        b.x = c.x;
        b.y = c.y;
        b.rotation = c.rotation;
        s.house = homeOf(s.buildings);
        break;
      }
      case 'save_layout': {
        // SEN-C-800：先核对每座都在、要拆的能拆，再拆、再一起挪到最终位置，最后按最终布局逐座核对挪过的（s 是副本，拒绝时整批不落盘）。
        // SEN-C-816：拆掉的棚里的动物进背包（demolish）。
        for (const id of [...c.moves.map(m => m.building), ...c.demolish])
          if (!s.buildings.some(b => b.id === id)) return fail('NO_BUILDING', { building: id });
        for (const id of c.demolish) {
          const refused = demolishRefusal(rules, s.buildings.find(b => b.id === id)!);
          if (refused) return fail(refused.code, refused.detail);
        }
        for (const id of c.demolish) demolish(rules, s, s.buildings.find(b => b.id === id)!, now);
        for (const m of c.moves) Object.assign(s.buildings.find(b => b.id === m.building)!, { x: m.x, y: m.y, rotation: m.rotation });
        for (const m of c.moves) {
          const spot = spotRefusal(rules, s, s.buildings.find(b => b.id === m.building)!, m.building, ctx);
          if (spot) return fail(spot.code, { ...spot.detail, building: m.building });
        }
        s.house = homeOf(s.buildings);
        break;
      }
      case 'clear_obstacle': {
        // C-290：报了类就得是配过的类；掉落按这一类给，一块地一辈子最多 max_objects 次，过了照样清、不再给。
        const drop = clearDropOf(rules, c.role);
        if (c.role !== undefined && !drop) return fail('UNKNOWN_OBSTACLE', { role: c.role });
        if (s.cleared.includes(c.cell)) return fail('ALREADY_CLEARED');
        // C-354：有地块几何时格子要是服务端摆的一件杂物的编号格（NO_OBSTACLE），报了种类的要对得上（OBSTACLE_MISMATCH）；
        // 不报种类的旧客户端照旧（不给掉落）。
        if (ctx?.geometry) {
          const prop = ctx.yard!.props.find(([x, y]) => `${x},${y}` === c.cell);
          if (!prop) return fail('NO_OBSTACLE', { cell: c.cell });
          if (c.role !== undefined && c.role !== prop[4]) return fail('OBSTACLE_MISMATCH', { role: prop[4] });
        }
        if (s.cleared.length >= MAX_CELLS) return fail('TOO_MANY_CELLS');
        if ((refused = pay())) return refused;
        s.cleared.push(c.cell);
        // SEN-C-754：花 1 点体力给 1 点，杂草、灌木、树记采集，碎石记挖矿（没报种类的旧客户端不给）。
        onClear(rules, s, c.role, cost, rare);
        if (drop && c.role !== undefined) {
          const given = s.cleared_drops ?? {};
          if ((given[c.role] ?? 0) < drop.max_objects) {
            given[c.role] = (given[c.role] ?? 0) + 1;
            s.cleared_drops = given;
            s.bag[drop.item] = (s.bag[drop.item] ?? 0) + drop.amount;
          }
        }
        break;
      }
      case 'clear_wild': {
        // C-307：服务端自己记着刷出来的东西，类别、体力、掉落都按存档；客户端看到的类不对（长大了）就拒绝，不按旧价收体力。
        const w = s.wild?.[c.cell];
        if (!w) return fail('NO_WILD', { cell: c.cell });
        if (w.k !== c.kind) return fail('WILD_CHANGED', { kind: w.k });
        const role = wildClearOf(rules, w.k);
        const drop = role === null ? null : clearDropOf(rules, role);
        if ((refused = pay())) return refused;
        delete s.wild![c.cell];
        onClear(rules, s, role ?? undefined, cost, rare);
        if (drop) s.bag[drop.item] = (s.bag[drop.item] ?? 0) + drop.amount;
        break;
      }
      case 'till':
        if (!(s.bag[rules.till_tool] > 0)) return fail('NO_TOOL', { item: rules.till_tool });
        if (underBuilding(s, c.cell) || s.wild?.[c.cell]) return fail('CELL_OCCUPIED', { cells: [c.cell] });
        if (s.tilled.includes(c.cell)) return fail('ALREADY_TILLED');
        if (s.tilled.length >= MAX_CELLS) return fail('TOO_MANY_CELLS');
        {
          // C-37（Q-39）：只在核心区的合法空格开垦：外围、地块外、没清的原有杂物、保护通道上拒绝。
          const ground = groundRefusal(rules, s, ctx, [c.cell]);
          if (ground) return fail(ground.code, ground.detail);
          // SEN-C-776（R29）：开垦区满了不能再开垦（先去 Scott 那里扩地）。
          const fits = landRefusal(rules, s, 1, ctx);
          if (fits) return fail('NO_LAND', fits);
        }
        if ((refused = pay())) return refused;
        s.tilled.push(c.cell);
        // C-307：开垦的那一刻起算空着。
        if (rules.regrow) markIdle(s, c.cell, now);
        break;
      case 'flatten': {
        // C-292：不花体力（不在 PRICED_COMMANDS 里），开垦花的体力也不退；作物不退种子。
        if (!(s.bag[rules.till_tool] > 0)) return fail('NO_TOOL', { item: rules.till_tool });
        const crop = s.crops[c.cell];
        if (!s.tilled.includes(c.cell) && !crop) return fail('NOT_TILLED');
        if (crop && c.crop !== true) return fail('HAS_CROP', { crop: crop.crop });
        s.tilled = s.tilled.filter(cell => cell !== c.cell);
        delete s.crops[c.cell];
        // C-307：铲回空地后不再是空耕地。
        if (s.idle) delete s.idle[c.cell];
        break;
      }
      case 'sow': {
        const rule = rules.crops[c.crop];
        if (!rule) return fail('UNKNOWN_CROP');
        if (!s.tilled.includes(c.cell)) return fail('NOT_TILLED');
        if (s.crops[c.cell]) return fail('CELL_OCCUPIED', { cells: [c.cell] });
        if (!(s.bag[rule.seed] > 0)) return fail('NO_SEED', { item: rule.seed });
        // SEN-C-780：拿稀有材料当种子的（金南瓜用金种子）要种植到这种作物的等级。别的种子照 C-231：背包里有就能播，等级只拦 Jasmine 卖种子。
        const needFarming = isRare(rules, rule.seed) ? rules.skills?.farming[c.crop] : undefined;
        if (needFarming !== undefined) {
          const farming = skillLevel(rules, s, 'farming');
          if (farming < needFarming) return fail('SKILL_LOW', { skill: 'farming', level: farming, need: needFarming });
        }
        if ((refused = pay())) return refused;
        take(s.bag, rule.seed, 1);
        // C-151：播下是干土，不计时，浇过水才开始长。
        s.crops[c.cell] = { crop: c.crop, planted_at: now, ripe_at: NEVER, watered_at: null };
        // C-307：种上了就不算空着。
        if (s.idle) delete s.idle[c.cell];
        break;
      }
      case 'draw_water': {
        // 服务端不知道人站在哪：“在井边”由客户端限定，这里核实这口井盖好了。
        const well = s.buildings.find(b => b.id === c.building);
        if (!well || well.type !== rules.watering.well) return fail('NO_WELL', { building: c.building });
        if (!(s.bag[rules.watering.pail] > 0)) return fail('NO_PAIL', { item: rules.watering.pail });
        // SEN-C-777（R20）：有大水壶一桶装得更多。SEN-C-830：有水泵水管不用打水（按满了拒绝，免得白花体力）。
        const uses = pailUses(rules, s.bag);
        if (s.pail_water >= uses || hasPump(rules, s.bag)) return fail('PAIL_FULL', { water: s.pail_water });
        if ((refused = pay())) return refused;
        s.pail_water = uses;
        break;
      }
      case 'water': {
        if (!(s.bag[rules.watering.pail] > 0)) return fail('NO_PAIL', { item: rules.watering.pail });
        const crop = s.crops[c.cell];
        if (!crop) return fail('NO_CROP');
        if (!isDry(crop)) return fail('ALREADY_WATERED');
        // SEN-C-830（R20）：有水泵水管时不用桶里的水。
        const piped = hasPump(rules, s.bag);
        if (!piped && s.pail_water <= 0) return fail('PAIL_EMPTY');
        const grow = rules.crops[crop.crop]?.grow_seconds;
        if (grow === undefined) return fail('UNKNOWN_CROP');
        if (!piped) s.pail_water -= 1;
        crop.watered_at = now;
        crop.ripe_at = now + grow * 1000;
        break;
      }
      case 'harvest': {
        const crop = s.crops[c.cell];
        if (!crop) return fail('NO_CROP');
        if (isDry(crop)) return fail('NOT_WATERED');
        if (now < crop.ripe_at) return fail('NOT_RIPE', { ripe_at: crop.ripe_at });
        delete s.crops[c.cell];
        // C-307：收完从这一刻起算空着。
        if (rules.regrow) markIdle(s, c.cell, now);
        // SEN-C-775：施过肥的多 bonus_percent%。
        const amount = (rules.crops[crop.crop]?.yield ?? 1) + fertilizerBonus(rules, c.cell, crop);
        s.bag[crop.crop] = (s.bag[crop.crop] ?? 0) + amount;
        // SEN-C-754：收一格给这种作物播一格的体力的种植经验；第一次收这种另给。
        onHarvest(rules, s, crop.crop, rare);
        break;
      }
      case 'sell': {
        // 单价只看服务端配置；请求里没有价格字段。C-224：菜按菜谱的三档售价。
        // SEN-C-830（R20）：金铃项圈这类按背包里的东西加价（processing.sell_bonus）。
        const price = sellPrice(rules, c.item, s.bag);
        if (price === undefined) return fail('NOT_SELLABLE', { item: c.item });
        const have = s.bag[c.item] ?? 0;
        if (have < c.count) return fail('NOT_ENOUGH', { item: c.item, have, need: c.count });
        // SEN-C-818：锁住的部分不能卖（有几个减锁几个，小于 0 就是全锁着）。
        const locked = lockedOf(s, c.item);
        if (have - locked < c.count) return fail('LOCKED', { item: c.item, have, locked, need: c.count });
        const earned = price * c.count;
        if (s.coins + earned > MAX_COINS) return fail('COINS_CAP', { coins: s.coins, max: MAX_COINS });
        take(s.bag, c.item, c.count);
        s.coins += earned;
        s.sales += 1;
        break;
      }
      case 'set_lock': {
        // SEN-C-818：只有 Jasmine 按 sell_prices 收的东西能锁；个数不看拥有数（SEN-Q-1284），上限看规则。
        if (!Object.hasOwn(eco.sell_prices, c.item)) return fail('NOT_LOCKABLE', { item: c.item });
        const max = lockMax(rules);
        if (c.count > max) return fail('LOCK_RANGE', { count: c.count, max });
        if (c.count > 0) s.locks = { ...(s.locks ?? {}), [c.item]: c.count };
        else if (s.locks && Object.hasOwn(s.locks, c.item)) {
          delete s.locks[c.item];
          if (!Object.keys(s.locks).length) delete s.locks;
        }
        break;
      }
      case 'buy': {
        // SEN-C-507：在售的装扮部件（wardrobe.prices）。一次一件；已拥有的（含内置）不能再买；金币按配置单价扣，记进 parts_bought。
        const partCost = partPrice(rules.wardrobe, c.item);
        if (partCost !== undefined) {
          if (c.count !== 1) return fail('BAD_COUNT', { item: c.item, max: 1 });
          if (ctx?.wardrobe?.builtin.has(c.item) || Object.hasOwn(s.parts_bought ?? {}, c.item)) return fail('PART_OWNED', { item: c.item });
          if (s.coins < partCost) return fail('NOT_ENOUGH_COINS', { coins: s.coins, need: partCost });
          s.coins -= partCost;
          s.parts_bought = { ...s.parts_bought, [c.item]: now };
          break;
        }
        // SEN-C-775（R14）：树苗一次一棵，先农场等级、再种植等级、最后金币；这块地上这种树（种着的加背包里的）每多一棵 × growth。
        const tree = saplingTree(rules, c.item);
        if (tree) {
          if (c.count !== 1) return fail('BAD_COUNT', { item: c.item, max: 1 });
          // SEN-C-778：树苗在 Jasmine 那里卖（农夫市集上线前），带了别的摊位不卖。
          if (c.shop !== undefined && c.shop !== MARKET_SHOP) return fail('NOT_FOR_SALE', { item: c.item, shop: c.shop });
          const sp = rules.buildings[tree].sapling!;
          if (s.level < sp.min_level) return fail('CONDITION_NOT_MET', { level: s.level, min_level: sp.min_level });
          const farming = skillLevel(rules, s, 'farming');
          if (farming < sp.farming) return fail('SKILL_LOW', { skill: 'farming', level: farming, need: sp.farming });
          const cost = saplingPrice(rules, s, tree);
          if (s.coins < cost) return fail('NOT_ENOUGH_COINS', { coins: s.coins, need: cost });
          s.coins -= cost;
          s.bag[c.item] = (s.bag[c.item] ?? 0) + 1;
          break;
        }
        // 单价只看服务端配置；请求里的价格在 parseFarmCommands 已丢掉。
        const price = Object.hasOwn(eco.buy_prices, c.item) ? eco.buy_prices[c.item] : undefined;
        if (price === undefined) return fail('NOT_FOR_SALE', { item: c.item });
        // SEN-C-778（R47、R48）：带了摊位的，这个摊得卖它（家门口小摊只卖 3 种初级种子和木石，渔具摊只卖竿和饵，其余在 Jasmine）。
        // “人在哪个摊”由客户端限定；不带摊位的旧客户端照旧按单价卖。
        if (c.shop !== undefined && shopOf(rules, c.item) !== c.shop) return fail('NOT_FOR_SALE', { item: c.item, shop: c.shop });
        // C-231（SEN-Q-342）：卷心菜、玉米 2 级、南瓜 4 级起 Jasmine 才卖种子。
        const minLevel = seedLevel(rules, c.item);
        if (s.level < minLevel) return fail('CONDITION_NOT_MET', { level: s.level, min_level: minLevel });
        // SEN-C-775（R14）：种子按种植等级卖。
        const needFarming = seedSkill(rules, c.item);
        if (needFarming > 1) {
          const farming = skillLevel(rules, s, 'farming');
          if (farming < needFarming) return fail('SKILL_LOW', { skill: 'farming', level: farming, need: needFarming });
        }
        const total = price * c.count;
        // C-232：鱼竿每种一根、鱼饵每天限量、碳素竿和亮片要 4 级（fishing.goods）；先核条件，再核金币。
        const limited = goodsRefusal(rules, s, c.item, c.count, now, fail);
        if (limited) return limited;
        // SEN-C-778：小摊的限量（木材、石头每天各 20 个），同钓饵的 DAILY_LIMIT；先核限量，再核金币。
        const daily = shopDaily(rules, c.item);
        if (daily !== undefined) {
          const day = dayKey(rules, now);
          const bought = s.shop_bought?.day === day ? s.shop_bought : { day, counts: {} };
          const had = bought.counts[c.item] ?? 0;
          if (had + c.count > daily) return fail('DAILY_LIMIT', { item: c.item, limit: daily, bought: had });
          s.shop_bought = { day, counts: { ...bought.counts, [c.item]: had + c.count } };
        }
        if (s.coins < total) return fail('NOT_ENOUGH_COINS', { coins: s.coins, need: total });
        s.coins -= total;
        s.bag[c.item] = (s.bag[c.item] ?? 0) + c.count;
        break;
      }
      case 'gather': {
        const o = parseObjectId(c.object);
        if (!o) return fail('UNKNOWN_OBJECT');
        if (!ctx || o.parcel_id !== ctx.parcel_id) return fail('NOT_YOUR_PARCEL');
        if (o.recipe_version !== eco.gather.recipe_version) return fail('STALE_RECIPE', { recipe_version: eco.gather.recipe_version });
        const src = gatherSourceOf(rules, o.model);
        if (!src) return fail('UNKNOWN_OBJECT');
        // 建筑占地、开垦格、作物格、清过障碍的格都在核心区，不是外围。
        if (underBuilding(s, o.cell) || s.tilled.includes(o.cell) || s.crops[o.cell] || s.cleared.includes(o.cell)) return fail('NOT_OUTER');
        // C-37：有地块几何时，物件所在格要是外围里能摆物件的格（外围、不在步行保留区，farm_walk.gd try_box），核心区的报
        // NOT_OUTER，地块外和保留区的报 NO_OBJECT；玩家报的位置要在地块上（BAD_POSITION）、离物件所在格中心不超过
        // gather.reach_m（TOO_FAR）；不报位置的看 gather.require_position（NO_POSITION）。
        if (ctx?.geometry) {
          const geo = ctx.geometry, flags = cellFlags(geo, o.cell);
          if (flags & CORE) return fail('NOT_OUTER');
          if (!outerPool(flags)) return fail('NO_OBJECT');
          const reach = eco.gather.reach_m;
          if (!c.at) {
            if (eco.gather.require_position) return fail('NO_POSITION');
          } else {
            if (!flagsAt(geo, Math.floor(c.at[0]), Math.floor(c.at[1]))) return fail('BAD_POSITION');
            const [ox, oy] = o.cell.split(',').map(Number);
            if (reach !== undefined && Math.hypot(c.at[0] - (ox + 0.5), c.at[1] - (oy + 0.5)) * GAME_CELL_M > reach)
              return fail('TOO_FAR', { reach_m: reach });
          }
        }
        const id = objectId(o);
        const respawnMs = eco.gather.respawn_seconds * 1000;
        const last = s.gathered[id];
        if (last !== undefined && now < last + respawnMs) return fail('NOT_RESPAWNED', { ready_at: last + respawnMs });
        for (const [k, at] of Object.entries(s.gathered)) if (now >= at + respawnMs) delete s.gathered[k];
        if (Object.keys(s.gathered).length >= MAX_GATHERED) return fail('TOO_MANY_OBJECTS', { max: MAX_GATHERED });
        // 服务端不知道外围真有哪些物件：同一类刷新期内最多采配方里该类最多摆放的个数，编造编号也拿不到更多。
        const live = Object.keys(s.gathered).filter(k => src.models.includes(parseObjectId(k)?.model ?? '')).length;
        if (live >= src.max_objects) return fail('TOO_MANY_OBJECTS', { max: src.max_objects });
        if ((refused = pay())) return refused;
        s.gathered[id] = now;
        s.bag[src.item] = (s.bag[src.item] ?? 0) + src.amount;
        // SEN-C-754：树、花记采集，石堆记挖矿，花 1 点体力给 1 点。
        onGather(rules, s, gatherKindOf(rules, src), cost, rare);
        break;
      }
      case 'claim_blueprint': {
        // SEN-C-776（R23、R24）：到级在 Scott 处免费领，每张领一次，记下就一直能建；开局就有的不用领（BLUEPRINT_CLAIMED）。
        const minLevel = blueprintLevel(rules, c.blueprint);
        if (minLevel === null) return fail('UNKNOWN_BLUEPRINT');
        if (blueprintOwned(rules, s.blueprints_claimed, c.blueprint)) return fail('BLUEPRINT_CLAIMED');
        if (s.level < minLevel) return fail('CONDITION_NOT_MET', { level: s.level, min_level: minLevel });
        s.blueprints_claimed[c.blueprint] = now;
        break;
      }
      case 'expand_land': {
        // SEN-C-776（R29–R31）：在 Scott 处买下一块扩地（客户端限定站位，同升级）。按买的先后，到级才能买；先材料后金币，不花体力。
        const l = rules.land;
        if (!l) return fail('NO_LAND_RULES');
        // SEN-C-779（SEN-Q-1249 选 C）：买来的地买下就整块开好，不能扩地。
        if (s.bought) return fail('LAND_MAX', { area: s.bought.cells });
        const offer = nextLandOffer(l, landCapOf(l, s, ctx?.geometry), landStepsOf(s));
        if (!offer) return fail('LAND_MAX', { area: landAreaOf(rules, s, ctx?.geometry) });
        if (s.level < offer.level) return fail('CONDITION_NOT_MET', { level: s.level, min_level: offer.level });
        for (const [item, need] of Object.entries(offer.items))
          if ((s.bag[item] ?? 0) < need) return fail('NOT_ENOUGH', { item, have: s.bag[item] ?? 0, need });
        if (s.coins < offer.coins) return fail('NOT_ENOUGH_COINS', { coins: s.coins, need: offer.coins });
        for (const [item, need] of Object.entries(offer.items)) take(s.bag, item, need);
        s.coins -= offer.coins;
        s.land_steps = landStepsOf(s) + 1;
        break;
      }
      case 'collect_line': {
        // SEN-C-779（R33）：在这块新地上收特色产线攒下的货，不花体力；第一块地没有产线（NO_LINE），没好报 LINE_NOT_READY。
        if (!s.bought) return fail('NO_LINE');
        if (!collectLine(rules, s.bought, s.bag, now)) return fail('LINE_NOT_READY', { ready_at: lineReady(rules, s.bought, now).next_at });
        break;
      }
      case 'feed': {
        // 服务端不知道人站在哪：在食盆前喂由客户端限定；这里核实建筑在、是养殖建筑、有动物、饲料槽放得下、有饲料。
        const b = s.buildings.find(x => x.id === c.building);
        if (!b) return fail('NO_BUILDING', { building: c.building });
        const rule = Object.hasOwn(rules.buildings, b.type) ? rules.buildings[b.type].livestock : undefined;
        if (!rule || !Array.isArray(b.animals)) return fail('NOT_LIVESTOCK', { building: c.building });
        // SEN-C-776（R25）、SEN-C-775（R15）：养殖开放前盖的空棚。
        if (!b.animals.length) return fail('NO_ANIMALS', { building: c.building });
        // C-181：一份 feed_amount 个（牛 5 根玉米〔C-231〕，鸡 1 根）。SEN-C-775（R16）：一次加 count 份进饲料槽。
        // C-186（C-186#8）：先查放不放得下，再查饲料——满了（地上的没捡），手里有没有饲料都喂不了。客户端 feed_refusal 同序。
        const n = c.count ?? 1;
        const portion = rule.feed_amount ?? 1;
        const mine = s.drops.filter(d => d.building === b.id);
        // SEN-C-777（R37）：买了自动喂料器，饲料槽按 16 小时。
        const cap = troughCap(rule, b.animals.length, troughHours(rules, s, rule.trough_hours));
        if (mine.length + n > cap) return fail('TROUGH_FULL', { max: cap, have: mine.length });
        if ((s.bag[rule.feed] ?? 0) < portion * n) return fail('NO_FEED', { item: rule.feed, have: s.bag[rule.feed] ?? 0, need: portion * n });
        if ((refused = pay())) return refused;
        take(s.bag, rule.feed, portion * n);
        queueMeals(rules, s, b, rule, mine, n, now);
        break;
      }
      case 'fertilize': {
        // SEN-C-775（R14）：种下还没收的一格；种植到级；金币够。不花体力。
        const fz = rules.fertilizer;
        if (!fz) return fail('NO_FERTILIZER');
        const crop = s.crops[c.cell];
        if (!crop) return fail('NO_CROP');
        if (crop.fertilized) return fail('ALREADY_FERTILIZED');
        const farming = skillLevel(rules, s, 'farming');
        if (farming < fz.farming) return fail('SKILL_LOW', { skill: 'farming', level: farming, need: fz.farming });
        if (s.coins < fz.coins) return fail('NOT_ENOUGH_COINS', { coins: s.coins, need: fz.coins });
        if (ctx?.keyed_rolls && !key) return fail('NO_ROLL_KEY');
        s.coins -= fz.coins;
        crop.fertilized = true;
        // C-775#48：多出零头的那一掷在施肥时由服务端定，客户端事先算不出。SEN-C-848：按存档的钥匙和这一茬作物（地块、格子、种下时刻）
        // 掷，重发同一批、换个时候施都一样；没有钥匙（本地替身、共用用例）时按地块、格子、种下和施肥时刻算。
        crop.fertilizer_roll = (key ? keyedRoll(key, `fertilizer:${ctx?.parcel_id ?? ''}:${c.cell}:${crop.planted_at}`)
          : hash32(`${ctx?.parcel_id ?? ''}:${c.cell}:${crop.planted_at}:${now}`)) % 100;
        break;
      }
      case 'pick_fruit': {
        // SEN-C-775（R14）：收一棵果树上熟了的（最多挂 max_hang 次），花 1 体力。没挂满时没熟满一轮的进度留着（C-775#48），
        // 挂满了（满了就不再长）从今天重新数。
        const b = s.buildings.find(x => x.id === c.building);
        if (!b) return fail('NO_BUILDING', { building: c.building });
        const fruit = Object.hasOwn(rules.buildings, b.type) ? rules.buildings[b.type].fruit : undefined;
        if (!fruit) return fail('NOT_TREE', { building: c.building });
        const ripe = fruitsHanging(rules, b, now);
        if (ripe < 1) return fail('NOT_RIPE', { ready_at: fruitReadyAt(rules, b) });
        if ((refused = pay())) return refused;
        const got = ripe * fruit.amount;
        s.bag[fruit.item] = (s.bag[fruit.item] ?? 0) + got;
        b.fruit_day = fruitDayAfterPick(rules, b, now);
        onFruit(rules, s, b.type, got, rare);
        break;
      }
      case 'buy_animal': {
        // SEN-C-600：在 Scott 处（客户端限定，同升级不查站位）买动物。价格和上限只看服务端规则（livestock.buy）；先核上限，再核
        // 饲料、金币（同 upgrade_farm 先材料后金币），不够整批拒绝、什么都不扣。不花体力，不动喂养和掉落。
        // SEN-C-775（R15）：第一只（buy.first）要农场到 open.level（CONDITION_NOT_MET）；每一只要的养殖等级（SKILL_LOW）在上限之后、
        // 饲料和金币之前核。SEN-C-816：买到的进背包；上限是这一种一共几只（棚里 + 背包里，名额），价钱也按它取，棚满了也能买。
        const b = s.buildings.find(x => x.id === c.building);
        if (!b) return fail('NO_BUILDING', { building: c.building });
        const rule = Object.hasOwn(rules.buildings, b.type) ? rules.buildings[b.type].livestock : undefined;
        if (!rule || !Array.isArray(b.animals)) return fail('NOT_LIVESTOCK', { building: c.building });
        if (!rule.buy) return fail('NOT_FOR_SALE', { building: c.building });
        const owned = ownedAnimals(s, b.type);
        if (owned >= rule.buy.max) return fail('ANIMAL_LIMIT', { building: c.building, max: rule.buy.max });
        // SEN-C-825（R15）：一次买下一整批（nextAnimals）。名额剩得下这一批才能买：各批到 buy.max 为止，所以 buy.max 只在用完时挡；
        // 养殖等级定“你一共能有几只”，这一批要的养殖等级不到时整批拒（SKILL_LOW）。
        const next = nextAnimals(rule, owned);
        if (!next) return fail('NOT_FOR_SALE', { building: c.building });
        if (!owned && rule.open && s.level < rule.open.level)
          return fail('CONDITION_NOT_MET', { level: s.level, min_level: rule.open.level, skill: 'ranching' });
        if (next.ranching > 1) {
          const ranching = skillLevel(rules, s, 'ranching');
          if (ranching < next.ranching) return fail('SKILL_LOW', { skill: 'ranching', level: ranching, need: next.ranching });
        }
        const have = s.bag[rule.feed] ?? 0;
        if (have < next.feed) return fail('NOT_ENOUGH', { item: rule.feed, have, need: next.feed });
        if (s.coins < next.coins) return fail('NOT_ENOUGH_COINS', { coins: s.coins, need: next.coins });
        if (next.feed > 0) take(s.bag, rule.feed, next.feed);
        s.coins -= next.coins;
        toBag(s, b.type, next.animals);
        break;
      }
      case 'place_animal': {
        // SEN-C-816（设计 SEN-C-784 §4）：人在不在这块地上由客户端限定（命令只改这块地上的棚）；这里核实棚在、是养殖棚、背包里有这一种、
        // 棚没满。放的是这一种最早进背包的一只，接在棚里动物的末尾。不花体力。
        const b = s.buildings.find(x => x.id === c.building);
        if (!b) return fail('NO_BUILDING', { building: c.building });
        const rule = Object.hasOwn(rules.buildings, b.type) ? rules.buildings[b.type].livestock : undefined;
        if (!rule || !Array.isArray(b.animals)) return fail('NOT_LIVESTOCK', { building: c.building });
        const waiting = s.bag_animals?.[b.type] ?? [];
        if (!waiting.length) return fail('NO_ANIMAL', { building: c.building, animal: b.type });
        // SEN-C-795（细则 3）：住得下几只看这一座的等级。
        const cap = houseCapacity(rule, houseLevelOf(rule, b));
        if (b.animals.length >= cap) return fail('HOUSE_FULL', { building: c.building, max: cap });
        const [look, ...rest] = waiting;
        if (rest.length) s.bag_animals![b.type] = rest;
        else delete s.bag_animals![b.type];
        if (!Object.keys(s.bag_animals!).length) delete s.bag_animals;
        b.animals = [...b.animals, look];
        break;
      }
      case 'stow_animal': {
        // SEN-C-816（设计 SEN-C-784 §5，SEN-C-771 细则 5）：收这座棚里最后住进来的一只（按种收，不挑哪一只）。它已经下了的产物进背包、
        // 照常给经验；正在产的那一份没了；饲料槽里排在它后面的几份重新排给棚里其它动物，一只都不剩时退回饲料。不花体力。
        const b = s.buildings.find(x => x.id === c.building);
        if (!b) return fail('NO_BUILDING', { building: c.building });
        const rule = Object.hasOwn(rules.buildings, b.type) ? rules.buildings[b.type].livestock : undefined;
        if (!rule || !Array.isArray(b.animals)) return fail('NOT_LIVESTOCK', { building: c.building });
        if (!b.animals.length) return fail('NO_ANIMALS', { building: c.building });
        const last = b.animals.length - 1;
        const its = s.drops.filter(d => d.building === b.id && d.animal === last);
        for (const d of its.filter(x => x.ready_at <= now)) {
          s.bag[d.item] = (s.bag[d.item] ?? 0) + d.amount;
          onPickUp(rules, s, d.item);
        }
        const queued = Math.max(0, its.filter(x => x.ready_at > now).length - 1);
        s.drops = s.drops.filter(d => !(d.building === b.id && d.animal === last));
        toBag(s, b.type, [b.animals[last]]);
        b.animals = b.animals.slice(0, last);
        if (queued && b.animals.length) queueMeals(rules, s, b, rule, s.drops.filter(d => d.building === b.id), queued, now);
        else if (queued) s.bag[rule.feed] = (s.bag[rule.feed] ?? 0) + queued * (rule.feed_amount ?? 1);
        break;
      }
      case 'upgrade_building': {
        // SEN-C-795（R17 每栋单独升，SEN-Q-1254 A，SEN-C-771 第 2 版细则 1）：只升这一座、只付这一座的钱，价钱照规则 livestock.levels，
        // 不随座数涨、不加占地。按顺序升（要三级先得是二级）；到农场等级才能升；先核材料再核金币（同 upgrade_farm），不花体力。
        // 升完马上生效（住得下的只数、加成从下一份喂的起算），正在产的那份不动。“在自家地上挑一座”由客户端限定。
        const b = s.buildings.find(x => x.id === c.building);
        if (!b) return fail('NO_BUILDING', { building: c.building });
        const rule = Object.hasOwn(rules.buildings, b.type) ? rules.buildings[b.type].livestock : undefined;
        if (!rule?.levels?.length) return fail('NOT_UPGRADABLE', { building: c.building });
        const level = houseLevelOf(rule, b);
        const next = nextHouseLevel(rule, level);
        if (!next) return fail('BUILDING_MAX_LEVEL', { building: c.building, level });
        if (s.level < next.farm_level) return fail('CONDITION_NOT_MET', { level: s.level, min_level: next.farm_level });
        for (const [item, need] of Object.entries(next.materials))
          if ((s.bag[item] ?? 0) < need) return fail('NOT_ENOUGH', { item, have: s.bag[item] ?? 0, need });
        if (s.coins < next.coins) return fail('NOT_ENOUGH_COINS', { coins: s.coins, need: next.coins });
        for (const [item, need] of Object.entries(next.materials)) take(s.bag, item, need);
        s.coins -= next.coins;
        b.level = level + 1;
        break;
      }
      case 'pick_up': {
        // “人走近”只有客户端知道；服务端核实掉落物在、已经下了。捡过就删，同一个编号不会再有。
        const at = s.drops.findIndex(d => d.id === c.drop);
        if (at < 0) return fail('NO_DROP', { drop: c.drop });
        const d = s.drops[at];
        if (now < d.ready_at) return fail('NOT_READY', { ready_at: d.ready_at });
        s.drops.splice(at, 1);
        s.bag[d.item] = (s.bag[d.item] ?? 0) + d.amount;
        // SEN-C-754：捡一份蛋、奶、毛给养殖经验。
        onPickUp(rules, s, d.item, rare);
        break;
      }
      case 'upgrade_farm': {
        // 在 Scott 处升级（C-152）：服务端不知道人站在哪，“在 Scott 那里”由客户端限定。先核材料（按配置先后）再核金币，不花体力。
        // SEN-C-754（R7、R10）：材料里有别的技能的产物（@fish 任意一种鱼），东西之后核技能等级（SKILL_LOW），最后核金币。
        const next = nextFarmLevel(rules, s.level);
        if (!next) return fail('MAX_LEVEL', { level: s.level });
        for (const [item, need] of Object.entries(next.items)) {
          const have = levelItemIds(rules, item).reduce((n, id) => n + (s.bag[id] ?? 0), 0);
          if (have < need) return fail('NOT_ENOUGH', { item, have, need });
        }
        const short = skillShort(rules, s, next.skills);
        if (short) return fail('SKILL_LOW', short);
        if (s.coins < next.coins) return fail('NOT_ENOUGH_COINS', { coins: s.coins, need: next.coins });
        for (const [item, n] of Object.entries(next.items)) {
          let left = n;
          for (const id of levelItemIds(rules, item)) {
            const give = Math.min(left, s.bag[id] ?? 0);
            if (give > 0) take(s.bag, id, give);
            left -= give;
          }
        }
        s.coins -= next.coins;
        for (const [item, n] of Object.entries(next.gift ?? {})) s.bag[item] = (s.bag[item] ?? 0) + n;
        // 体力上限跟着加；体力已在本批开头结算到 now，满条时计时从 now 起，所以新加的上限从现在开始回。
        s.level = next.level;
        // SEN-C-816：养殖开放的这一级送的开局动物进背包（giftAnimals），不住进棚。
        giftAnimals(rules, s);
        break;
      }
      case 'accept_request': case 'deliver_request': case 'drop_request': {
        // 在驿站委托板前（C-191）：服务端不知道人站在哪，“在驿站”由客户端限定。
        const refusal = requestCommand(rules, s, c, now, fail as Parameters<typeof requestCommand>[4], MAX_COINS);
        if (refusal) return refusal;
        break;
      }
      case 'cook': case 'cook_inputs': case 'collect_dish': case 'eat': case 'buy_kitchen_upgrade': case 'cabinet_take': {
        // C-224：在小屋里（客户端限定）；服务端核实有小屋、灶、锅、时间和原料。都不花体力。
        // SEN-C-225：在 Scott 处买厨房升级（等级、材料、金币）；保温柜里拿菜。
        const refusal = kitchenCommand(rules, s, c, now, s.buildings.some(b => b.type === HOME_BUILDING));
        if (refusal) return fail(refusal.code, refusal.detail);
        break;
      }
      case 'visit_pier': case 'cast_line': case 'reel_line': case 'cancel_line': {
        // 在码头沿边（C-232）：“人在码头”由客户端限定；结果由服务端定（fishing.ts）。C-297：投竿站的位置按 fishing.pier 核实离水够近。
        // SEN-C-754（R6）：钓鱼农场 2 级开，之前不能投竿。
        if (c.type === 'cast_line') {
          const locked = openRefusal(rules, s, 'fishing');
          if (locked) return fail(locked.code, locked.detail);
        }
        const refusal = fishingCommand(rules, s, c, now, ctx?.parcel_id ?? '', fail, ctx?.cast_seed, rare);
        if (refusal) return refusal;
        break;
      }
      case 'pizza_open': case 'pizza_close': case 'pizza_ask': case 'pizza_talk': case 'pizza_serve': case 'pizza_drop': {
        // SEN-C-437：在北滩披萨店里（客户端限定，同厨房不查站位）；订单、判分、奖励由服务端定（pizza.ts）。SEN-C-478：开店一组 5 位。
        // SEN-C-848：正式服按存档的钥匙和单号掷（pizza.ts）；还没有钥匙的，要掷数的开店、交单、放走拒绝。
        if (ctx?.keyed_rolls && !key && (c.type === 'pizza_open' || c.type === 'pizza_serve' || c.type === 'pizza_drop')) return fail('NO_ROLL_KEY');
        const refusal = pizzaCommand(rules, s, c, now, ctx?.parcel_id ?? '', fail, MAX_COINS, key);
        if (refusal) return refusal;
        break;
      }
      case 'process': case 'collect_goods': case 'craft': case 'buy_farm_upgrade': case 'set_trap': case 'collect_trap': {
        // SEN-C-777：在加工建筑、工作台前（客户端限定），买升级在 Scott 处，鱼笼在码头（客户端限定）；都不花体力（R5）。
        // SEN-C-857：鱼笼的鱼在放下时定。正式服按存档的钥匙掷，标签 trap:<这份存档第几次放鱼笼>:<第几条>（rolls.ts），整批失败后重发
        // 还是同一个序号、同样的鱼；还没有钥匙的放鱼笼拒绝（NO_ROLL_KEY，路由先写钥匙，正常到不了）。不按放下的时刻：那是这次请求的
        // 服务端时间，每次重发都不同。没有钥匙的本地替身、共用用例照旧按地块、格子、放下的时刻和第几条算（cast_seed 给了就用它）。
        if (ctx?.keyed_rolls && !key && c.type === 'set_trap') return fail('NO_ROLL_KEY');
        const sets = trapSetsOf(s);
        const refusal = processingCommand(rules, s, c, now, key ? i => keyedRoll(key, `trap:${sets}:${i}`)
          : i => ctx?.cast_seed ? ctx.cast_seed() : hash32(`${ctx?.parcel_id ?? ''}:trap:${'trap' in c ? c.trap : 0}:${now}:${i}`));
        if (refusal) return fail(refusal.code, refusal.detail);
        if (key && c.type === 'set_trap') s.trap_sets = sets + 1;
        break;
      }
      case 'save_outfit': {
        // SEN-C-507：每件都要认得、已拥有（同一批前面刚买的也算）。
        if (!ctx?.wardrobe) return fail('WARDROBE_UNAVAILABLE');
        const refusal = outfitRefusal(ctx.wardrobe, s.parts_bought, c.appearance);
        if (refusal) return fail(refusal.code, refusal.detail);
        s.outfit = structuredClone(c.appearance);
        break;
      }
      case 'debug_coins': {
        // SEN-C-509：只在内部测试服；加完不超过金币上限（同出售）。
        if (ctx?.debug_coins !== true) return fail('DEBUG_COINS_DISABLED');
        if (s.coins + c.amount > MAX_COINS) return fail('COINS_CAP', { coins: s.coins, max: MAX_COINS });
        s.coins += c.amount;
        break;
      }
      case 'claim_seed_aid': {
        // 在 Jasmine 跟前（C-197）：服务端不知道人站在哪，“在 Jasmine 那里”由客户端限定。三条都满足、今天没领过才送。
        const refusal = claimSeedAid(rules, s, now);
        if (refusal) return fail(refusal.code, refusal.detail);
        break;
      }
      case 'claim_coffee': case 'drink_coffee': {
        // SEN-C-628：领在 Jasmine 跟前（客户端限定），喝在哪里都行；冷却、背包上限和回多少体力按规则 coffee。
        const refusal = c.type === 'claim_coffee' ? claimCoffee(rules, s, now) : drinkCoffee(rules, s, now);
        if (refusal) return fail(refusal.code, refusal.detail);
        break;
      }
    }
  }
  settleBoard(rules, s, now);
  return { ok: true, state: s };
}

/**
 * 新掉落物的落点：这栋建筑地上没被占的落点里挑一个。按掉落物编号错开，同一份存档总是挑同一个，不靠随机数。
 * SEN-C-775：饲料槽里排的份数可以比落点多，都占满了就按编号叠在一个已有落点上。
 */
function freeSpot(spots: number, taken: DropState[], id: number): number {
  const used = new Set(taken.map(d => d.spot));
  const free = Array.from({ length: spots }, (_, i) => i).filter(i => !used.has(i));
  return free.length ? free[(id * 7) % free.length] : (id * 7) % spots;
}

/** SEN-C-775（R15）：这种动物开放了没有：农场到 open.level、养殖到 open.ranching（没写 open 一直开）。 */
export function animalsOpen(rules: ParcelRules, s: ParcelFarmState, rule: LivestockRule): boolean {
  if (!rule.open) return true;
  return s.level >= rule.open.level && skillLevel(rules, s, 'ranching') >= (rule.open.ranching ?? 1);
}

/** SEN-C-775（R16）：从 start 开始吃的一份多久下（秒）：首次进入后 newbie.hours 小时内按新手期。 */
export function mealSeconds(rule: LivestockRule, s: ParcelFarmState, start: number): number {
  if (rule.newbie && s.welcomed_at !== null && start < s.welcomed_at + rule.newbie.hours * 3_600_000) return rule.newbie.produce_seconds;
  return rule.produce_seconds;
}

/**
 * SEN-C-775（R16）：往饲料槽加 n 份：每份给最早空下来的那只（一样早挑编号小的），开始吃的时刻 = max(now, 它上一份下的时刻)，
 * 当场写下这份产物的掉落物（下的时刻 = 开始 + mealSeconds）。mine 是这栋已有的掉落物（会往里加）。就地修改 s。
 */
function queueMeals(rules: ParcelRules, s: ParcelFarmState, b: BuildingState, rule: LivestockRule, mine: DropState[], n: number, now: number): void {
  const busy = b.animals!.map((_, i) => mine.reduce((t, d) => d.animal === i ? Math.max(t, d.ready_at) : t, -Infinity));
  for (let k = 0; k < n; k++) {
    let animal = 0;
    for (let i = 1; i < busy.length; i++) if (Math.max(now, busy[i]) < Math.max(now, busy[animal])) animal = i;
    const start = Math.max(now, busy[animal]);
    const id = ++s.drop_seq;
    const drop: DropState = { id, item: rule.product, amount: rule.amount + houseExtra(rule, b, id), building: b.id, animal, spot: freeSpot(rule.spots.length, mine, id),
      ready_at: start + mealSeconds(rule, s, start) * 1000 };
    s.drops.push(drop);
    mine.push(drop);
    busy[animal] = drop.ready_at;
  }
}

/**
 * SEN-C-795（细则 6）：升过级的这一座喂的一份多下几个：amount × 加成百分数的整数部分照给，零头按这一座和这一份的编号掷（hash32，
 * 客户端同一套），期望值正好多这么多（二级 15%、三级 30%：一个蛋的那份每 100 份约多 15 / 30 个）。只给住在这一座里的，卖价不变。
 */
export function houseExtra(rule: LivestockRule, b: BuildingState, dropId: number): number {
  const total = rule.amount * houseBonus(rule, houseLevelOf(rule, b));
  if (total <= 0) return 0;
  return Math.floor(total / 100) + (hash32(`house:${b.id}:${dropId}`) % 100 < total % 100 ? 1 : 0);
}

/**
 * SEN-C-775（R14）：施过肥的一格收的时候多几个：yield × bonus_percent% 的整数部分，零头看施肥时掷的 fertilizer_roll（0–99，
 * C-775#48）；没有这一项的（早先的存档）按格子和种下时刻掷（hash32）。
 */
export function fertilizerBonus(rules: ParcelRules, cell: string, crop: CropState): number {
  const fz = rules.fertilizer;
  if (!fz || !crop.fertilized) return 0;
  const total = (rules.crops[crop.crop]?.yield ?? 1) * fz.bonus_percent;
  const roll = crop.fertilizer_roll ?? hash32(`${cell}:${crop.planted_at}`) % 100;
  return Math.floor(total / 100) + (roll < total % 100 ? 1 : 0);
}

/** C-775#48：摘完以后从哪个玩家日接着数：没挂满时往后挪摘走的那几轮（零头留着），挂满了从今天数。 */
export function fruitDayAfterPick(rules: ParcelRules, b: BuildingState, now: number): number {
  const f = rules.buildings[b.type]?.fruit;
  const today = dayIndex(rules, now);
  if (!f) return today;
  const from = b.fruit_day ?? dayIndex(rules, b.built_at);
  const n = Math.floor((today - from) / f.every_days);
  return n >= f.max_hang ? today : from + n * f.every_days;
}

/** SEN-C-775（R14）：这棵果树现在挂着几次熟了的（0 到 max_hang）。 */
export function fruitsHanging(rules: ParcelRules, b: BuildingState, now: number): number {
  const f = rules.buildings[b.type]?.fruit;
  if (!f) return 0;
  const from = b.fruit_day ?? dayIndex(rules, b.built_at);
  return Math.max(0, Math.min(f.max_hang, Math.floor((dayIndex(rules, now) - from) / f.every_days)));
}

/** SEN-C-775：这棵果树下一次熟的服务端时刻（它那一天换日的时刻）。 */
export function fruitReadyAt(rules: ParcelRules, b: BuildingState): number {
  const f = rules.buildings[b.type]!.fruit!;
  const d = rules.energy.day;
  return ((b.fruit_day ?? dayIndex(rules, b.built_at)) + f.every_days) * 86_400_000 - (d.utc_offset_hours - d.rollover_hour) * 3_600_000;
}

/** SEN-C-775（R14）：在 Jasmine 那里再买一棵 tree 的树苗要多少金币：第一棵的价 × growth 的（这块地上种着的加背包里的树苗）次方，四舍五入。 */
export function saplingPrice(rules: ParcelRules, s: ParcelFarmState, tree: string): number {
  const b = rules.buildings[tree];
  const owned = s.buildings.filter(x => x.type === tree).length + (s.bag[b.blueprint] ?? 0);
  return Math.round(b.sapling!.coins * b.sapling!.growth ** owned);
}

/**
 * 农场升级要交的一项在背包里按什么先后拿（SEN-C-754）：普通物品就是它自己；FISH_ANY 是钓鱼规则里的每种鱼，先拿卖价最低的，
 * 一样低的按钓鱼规则里的先后。客户端 parcel_farm.gd level_item_ids 同序。
 */
export function levelItemIds(rules: ParcelRules, item: string): string[] {
  // SEN-C-777：要交的菜（dish_<菜>，6 级的生菜沙拉）哪种品质都算，先交普通的。
  const dish = parseDish(item);
  if (dish && dish.quality === 0 && rules.kitchen && Object.hasOwn(rules.kitchen.recipes, dish.recipe)) return [item, `${item}@good`, `${item}@perfect`];
  if (item !== FISH_ANY) return [item];
  const price = (id: string) => rules.economy.sell_prices[id] ?? Number.MAX_SAFE_INTEGER;
  return Object.keys(rules.fishing?.fish ?? {}).map((id, i) => [id, i] as const)
    .sort((a, b) => price(a[0]) - price(b[0]) || a[1] - b[1]).map(([id]) => id);
}

/** 外围采集物件的类（economy.gather.sources 的键：tree、flower、rock）。 */
function gatherKindOf(rules: ParcelRules, src: object): string {
  return Object.entries(rules.economy.gather.sources).find(([, v]) => v === src)?.[0] ?? '';
}

function take(bag: Record<string, number>, id: string, n: number): void {
  bag[id] -= n;
  if (bag[id] <= 0) delete bag[id];
}
