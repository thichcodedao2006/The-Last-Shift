--!strict
-- Quy định các kiểu để không bị lỗi khi tự ghi tay
-- Attribute "State" trên Player; chỉ PlayerState được ghi
export type PlayerStateName = "Alive" | "Hiding" | "Downed" | "Dead"

export type MonsterMode = "Normal" | "Alarm" | "Siren" | "Suppressed"

export type MonsterState = "Patrol" | "Suspicious" | "Chase" | "Catch" | "Leave"


export type DoorState = "Open" | "Closed" | "Locked"

export type NightResult = {
	Night: number,         
	Won: boolean,
	Reason: string,         
	Survivors: { Player },  
	TasksDone: number,
	TasksMin: number,
	Unlocked: { Player }?, -- người được mở đêm sau khi thắng; nil thì mọi người của đêm (Thành 17/12)
}

return {}