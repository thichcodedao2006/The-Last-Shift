--!strict
-- 4 nhân vật người chơi chọn ở lobby. Khoá là mã role, trùng khoá VaiTro trong CauHinhDongPhuc (đồ của từng role).
-- Order: thứ tự panel ở bảng chọn. Portrait: chân dung 256×256, dùng ở bảng chọn và hàng đồng đội.
export type RoleDef = { Name: string, Order: number, Portrait: string }

local Roles: { [string]: RoleDef } = {
	ThayCung = { Name = "The Shaman", Order = 1, Portrait = "rbxassetid://78431365439440" },
	BayCho = { Name = "Speedy Seven", Order = 2, Portrait = "rbxassetid://120299198269454" },
	Takudo = { Name = "Master Takudo", Order = 3, Portrait = "rbxassetid://86708516967812" },
	VuaSinhTon = { Name = "Survival King", Order = 4, Portrait = "rbxassetid://101480217781004" },
}

return table.freeze(Roles)
