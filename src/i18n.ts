import i18n from 'i18next'
import { initReactI18next } from 'react-i18next'

void i18n.use(initReactI18next).init({
  lng: 'ar',
  fallbackLng: 'ar',
  interpolation: { escapeValue: false },
  resources: {
    ar: { translation: {
      appName: 'بيتنا', tagline: 'فلوسنا في بيت واحد', home: 'الرئيسية', feed: 'السجل', bills: 'الفواتير', reports: 'التقارير', settings: 'الإعدادات',
      deposit: 'إيداع', expense: 'مصروف', save: 'احفظ العملية', cancel: 'إلغاء', fund: 'من الخزينة', ownPocket: 'من جيبي',
      synced: 'متزامن', syncing: 'بيزامن', offline: 'بانتظار النت', review: 'مراجعة',
    } },
    en: { translation: {
      appName: 'Baytna', tagline: 'Our money, one home', home: 'Home', feed: 'Feed', bills: 'Bills', reports: 'Reports', settings: 'Settings',
      deposit: 'Deposit', expense: 'Expense', save: 'Save', cancel: 'Cancel', fund: 'From fund', ownPocket: 'From my pocket',
      synced: 'Synced', syncing: 'Syncing', offline: 'Waiting for internet', review: 'Review',
    } }
  }
})

export default i18n
