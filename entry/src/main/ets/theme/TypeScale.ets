/**
 * 字号三级单源（设计 §2.7.2、D11 / D25）：页面标题 / 选项正文 / 辅助说明。
 *
 * 收在一处的原因：同一个「正文」在过去三个文件里各是一个数，改字号要改三处、还改不齐。
 * 三级收在这里之后，改字号只改这一个文件。
 *
 * 取值：页面标题 20fp 加粗 · 选项正文 15fp · 辅助说明 13fp。
 * 「加粗」不在本文件：字重不是字号层级的一部分，由用它的地方按场合决定。
 * 分组标题级（16fp）已取消：账号列表不再分区，该级失去唯一使用者（D25）。
 */
export const FONT_PAGE_TITLE: number = 20;
/** HDS 标题栏主标题同档字号（批 #76 第二轮上机读数对齐）：宽主从分栏左栏父标题行用它，与右栏 HDS 标题同行同档。 */
export const FONT_TITLE_BAR: number = 24;
export const FONT_BODY: number = 15;
export const FONT_HINT: number = 13;
/** 正文行高单源（批 #73 / 设计 §2.7.9）：声明常驻块等多行正文用；不让行高在页内各写一个数。 */
export const LINE_HEIGHT_BODY: number = 22;
/** 辅助级行高单源（批 #73）：13fp 辅助文字用；与字号三级同文件收口。 */
export const LINE_HEIGHT_HINT: number = 19;
