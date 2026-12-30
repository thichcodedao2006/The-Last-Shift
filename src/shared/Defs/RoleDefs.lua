--!strict
-- 4 nhân vật người chơi chọn ở lobby. Khoá là mã role, trùng khoá VaiTro trong CauHinhDongPhuc (đồ của từng role).
-- Order: thứ tự panel ở bảng chọn. Portrait: chân dung 256×256, dùng ở bảng chọn và hàng đồng đội.
-- Perk: câu ngắn ở bảng chọn, nói đúng số trong Config.Roles và Config.SelfSave.
export type RoleDef = { Name: string, Order: number, Portrait: string, Perk: string }

local Roles: { [string]: RoleDef } = {
	ThayCung = { Name = "The Shaman", Order = 1, Portrait = "rbxassetid://78431365439440",
		Perk = "Iron nerves: 125 sanity instead of 100" },
	BayCho = { Name = "Speedy Seven", Order = 2, Portrait = "rbxassetid://120299198269454",
		Perk = "Runs 20% faster, but tires in 9 seconds" },
	Takudo = { Name = "Master Takudo", Order = 3, Portrait = "rbxassetid://86708516967812",
		Perk = "Quiet steps, 25% more stamina" },
	VuaSinhTon = { Name = "Survival King", Order = 4, Portrait = "rbxassetid://101480217781004",
		Perk = "Slips free when caught, once every 8 min" },
}

return table.freeze(Roles)
