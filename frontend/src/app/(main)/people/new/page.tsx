/**
 * @project AncestorTree
 * @file src/app/(main)/people/new/page.tsx
 * @description New person creation page with parent selection
 * @version 2.0.0
 * @updated 2026-02-25
 */

'use client';

import { useState } from 'react';
import { useCreateChildPerson, useCreatePerson } from '@/hooks/use-people';
import { useAuth } from '@/components/auth/auth-provider';
import { PersonForm } from '@/components/people/person-form';
import { PersonCombobox } from '@/components/shared/person-combobox';
import { Button } from '@/components/ui/button';
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card';
import { ArrowLeft, Lock, Users } from 'lucide-react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { toast } from 'sonner';
import type { PersonFormData } from '@/lib/validations/person';
import type { SearchPerson } from '@/types';
import { canAccessPersonCreationForm } from '@/lib/person-creation-access';

// ─── NewPersonPage ────────────────────────────────────────────────────────────

export default function NewPersonPage() {
  const router = useRouter();
  const { profile, isLoading: authLoading } = useAuth();
  const createRootMutation = useCreatePerson();
  const createChildMutation = useCreateChildPerson();

  const [selectedFather, setSelectedFather] = useState<SearchPerson | null>(null);
  const [selectedMother, setSelectedMother] = useState<SearchPerson | null>(null);

  // Derived: locked generation from parent (father takes priority, fall back to mother)
  const lockedGeneration = selectedFather
    ? selectedFather.generation + 1
    : selectedMother
      ? selectedMother.generation + 1
      : undefined;

  const handleSubmit = async (data: PersonFormData) => {
    try {
      if (!canAccessPersonCreationForm(profile)) {
        toast.error('Bạn không có quyền tạo thành viên');
        return;
      }

      const hasParentAnchor = Boolean(selectedFather || selectedMother);
      const isScopedEditor = profile?.role === 'editor' && Boolean(profile.edit_root_person_id);

      if (!hasParentAnchor && isScopedEditor) {
        toast.error('Editor theo nhánh phải chọn ít nhất một cha hoặc mẹ trong phạm vi được phép');
        return;
      }

      const person = hasParentAnchor
        ? await createChildMutation.mutateAsync({
          input: data,
          fatherId: selectedFather?.id || null,
          motherId: selectedMother?.id || null,
        })
        : await createRootMutation.mutateAsync(data);

      toast.success('Đã thêm thành công');
      router.push(`/people/${person.id}`);
    } catch (err: unknown) {
      const message = err instanceof Error ? err.message : String(err);
      console.error('Create person error:', err);
      toast.error(`Lỗi khi thêm mới: ${message}`);
    }
  };

  const isLoading = authLoading || createRootMutation.isPending || createChildMutation.isPending;

  if (authLoading) {
    return (
      <div className="container mx-auto p-4 max-w-4xl">
        <Card>
          <CardContent className="py-12 text-center text-muted-foreground">
            Đang xác minh quyền tạo thành viên...
          </CardContent>
        </Card>
      </div>
    );
  }

  if (!canAccessPersonCreationForm(profile)) {
    return (
      <div className="container mx-auto p-4 max-w-4xl">
        <Card className="border-orange-200">
          <CardContent className="py-12 text-center">
            <Lock className="h-10 w-10 text-orange-400 mx-auto mb-4" />
            <p className="text-orange-700 font-medium mb-2">Cần quyền chỉnh sửa gia phả</p>
            <p className="text-sm text-muted-foreground mb-4">
              Chỉ quản trị viên hoặc editor đang hoạt động mới được tạo thành viên.
            </p>
            <Button asChild variant="outline">
              <Link href="/people">
                <ArrowLeft className="h-4 w-4 mr-2" />
                Quay lại
              </Link>
            </Button>
          </CardContent>
        </Card>
      </div>
    );
  }

  return (
    <div className="container mx-auto p-4 max-w-4xl space-y-6">
      <div className="flex items-center gap-4">
        <Button asChild variant="ghost" size="sm">
          <Link href="/people">
            <ArrowLeft className="h-4 w-4 mr-2" />
            Quay lại
          </Link>
        </Button>
        <h1 className="text-2xl font-bold">Thêm thành viên mới</h1>
      </div>

      {/* Parent selection */}
      <Card>
        <CardHeader className="pb-3">
          <CardTitle className="text-base flex items-center gap-2">
            <Users className="h-4 w-4" />
            Thuộc gia đình (tùy chọn)
          </CardTitle>
          <p className="text-sm text-muted-foreground">
            Chọn cha/mẹ để xác định vị trí trong gia phả. Đời sẽ tự động = đời cha + 1.
          </p>
        </CardHeader>
        <CardContent className="grid grid-cols-1 sm:grid-cols-2 gap-4">
          <PersonCombobox
            label="Cha"
            selected={selectedFather}
            onSelect={setSelectedFather}
            excludeId={selectedMother?.id}
          />
          <PersonCombobox
            label="Mẹ"
            selected={selectedMother}
            onSelect={setSelectedMother}
            excludeId={selectedFather?.id}
          />
        </CardContent>
      </Card>

      <PersonForm
        onSubmit={handleSubmit}
        isLoading={isLoading}
        lockedGeneration={lockedGeneration}
      />
    </div>
  );
}
